pub mod audio;
#[cfg(any(windows, test))]
mod audio_rate;
mod managed;
mod renewal;
#[cfg(any(windows, test))]
mod endpoint_health;
pub mod screen;
pub mod voice_transport;

use serde_json::{json, Value};
use std::{
    collections::{HashMap, VecDeque},
    ffi::{c_char, CStr, CString},
    sync::{
        atomic::{AtomicBool, AtomicU32, Ordering},
        Arc, LazyLock, Mutex,
    },
};
use tokio::{runtime::Runtime, sync::watch, task::JoinHandle};

#[cfg(windows)]
mod windows;

static RUNTIME: LazyLock<Runtime> = LazyLock::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .unwrap()
});
static MEDIA: Mutex<Option<Arc<Media>>> = Mutex::new(None);
static SCREEN: Mutex<Option<Arc<Media>>> = Mutex::new(None);
#[cfg(windows)]
static MIC_PROBE: Mutex<Option<Arc<Media>>> = Mutex::new(None);

#[derive(Default)]
struct Media {
    #[cfg(any(windows, test))]
    input_health: endpoint_health::Health,
    #[cfg(any(windows, test))]
    output_health: endpoint_health::Health,
    capture_frames: AtomicU32,
    sent_frames: AtomicU32,
    received_frames: AtomicU32,
    relay_failures: AtomicU32,
    #[cfg(windows)]
    endpoints: Mutex<(Option<String>, Option<String>)>,
    session: i64,
    dimensions: Mutex<Option<[u32; 2]>>,
    voice_tokens: Mutex<Option<moq_net::auth::Tokens>>,
    screen_tokens: Mutex<Option<moq_net::auth::Tokens>>,
    screen_ticket: Mutex<Option<String>>,
    voice_ticket: Mutex<Option<String>>,
    screen_renewal: Mutex<Option<JoinHandle<()>>>,
    voice_renewal: Mutex<Option<JoinHandle<()>>>,
    screen_enabled: AtomicBool,
    #[cfg(windows)]
    capture_failed: AtomicBool,
    screen_denied: AtomicBool,
    screen_width: AtomicU32,
    screen_height: AtomicU32,
    voice: Mutex<Option<JoinHandle<()>>>,
    video: Mutex<Option<JoinHandle<()>>>,
    mic: AtomicBool,
    speaker: AtomicBool,
    volume: AtomicU32,
    active: AtomicBool,
    publishing: AtomicBool,
    capture: Mutex<VecDeque<Vec<i16>>>,
    output: Mutex<VecDeque<Vec<i16>>>,
    frame: Mutex<Option<Vec<u8>>>,
    source: Mutex<Option<watch::Sender<Vec<u8>>>>,
    levels: Mutex<HashMap<String, f32>>,
    rtt: AtomicU32,
    connected: AtomicBool,
    retired: AtomicBool,
    input_missing: AtomicBool,
    output_missing: AtomicBool,
    voice_denied: AtomicBool,
    voice_publisher: AtomicBool,
    screen_ready: AtomicBool,
}

impl Media {
    fn stop_voice(&self) {
        if let Some(task) = self.voice_renewal.lock().unwrap().take() { task.abort(); }
        self.retired.store(true, Ordering::Release);
        self.mic.store(false, Ordering::Release);
        self.connected.store(false, Ordering::Release);
        if let Some(task) = self.voice.lock().unwrap().take() {
            task.abort();
        }
        self.voice_denied.store(false, Ordering::Release);
        self.capture.lock().unwrap().clear();
        self.voice_tokens.lock().unwrap().take();
        self.output.lock().unwrap().clear();
        self.levels.lock().unwrap().clear();
    }
    fn stop_screen(&self) {
        if let Some(task) = self.screen_renewal.lock().unwrap().take() { task.abort(); }
        self.screen_enabled.store(false, Ordering::Release);
        self.screen_denied.store(false, Ordering::Release);
        self.active.store(false, Ordering::Release);
        self.screen_ready.store(false, Ordering::Release);
        self.publishing.store(false, Ordering::Release);
        if let Some(task) = self.video.lock().unwrap().take() {
            task.abort();
        }
        self.source.lock().unwrap().take();
        self.screen_tokens.lock().unwrap().take();
        self.frame.lock().unwrap().take();
    }
    fn push(&self, pcm: Vec<i16>) {
        if !self.mic.load(Ordering::Acquire) || pcm.len() != 960 {
            return;
        }
        self.capture_frames.fetch_add(1, Ordering::Relaxed);
        let mut input = self.capture.lock().unwrap();
        if input.len() >= 3 {
            input.pop_front();
        }
        input.push_back(pcm);
    }
    fn send_frame(&self, data: Vec<u8>) {
        if data.is_empty() || data.len() > 2_000_000 {
            return;
        }
        if data.len() > 24 && &data[..4] == b"WTA1" {
            let width = u16::from_be_bytes([data[4], data[5]]) as u32;
            let height = u16::from_be_bytes([data[6], data[7]]) as u32;
            self.screen_width.store(width, Ordering::Release);
            self.screen_height.store(height, Ordering::Release);
            *self.dimensions.lock().unwrap() = Some([width,height]);
        }
        if let Some(source) = self.source.lock().unwrap().as_ref() {
            if self.active.load(Ordering::Acquire) {
                source.send_replace(data);
            }
        }
    }
}

fn stop_screen() {
    if let Some(screen) = SCREEN.lock().unwrap().take() {
        screen.stop_screen();
    }
}

fn control(mut config: Value) -> anyhow::Result<Value> {
    let mut native_renewal = false;
    let media = MEDIA
        .lock()
        .unwrap()
        .get_or_insert_with(|| Arc::new(Media::default()))
        .clone();
    match config["action"].as_str().unwrap_or_default() {
        "renewVoice" | "renewScreen" => {
            let target = if config["action"] == "renewVoice" { media.clone() }
                else { SCREEN.lock().unwrap().clone().ok_or_else(|| anyhow::anyhow!("inactive screen"))? };
            let ticket = config["ticket"].as_str().ok_or_else(|| anyhow::anyhow!("missing ticket"))?;
            let parsed = ticket.parse::<moq_net::auth::Token>()?;
            let (saved, slot) = if config["action"] == "renewVoice" { (&target.voice_ticket, &target.voice_tokens) }
                else { (&target.screen_ticket, &target.screen_tokens) };
            *saved.lock().unwrap() = Some(ticket.to_owned());
            if let Some(tokens) = slot.lock().unwrap().as_ref() { tokens.set(vec![parsed]); }
            return Ok(json!({"renewed":true}));
        }
        #[cfg(windows)]
        "devices" => return Ok(windows::devices()),
        #[cfg(windows)]
        "probeInput" => {
            anyhow::ensure!(!media.mic.load(Ordering::Acquire), "microphone already enabled in voice");
            if let Some(probe) = MIC_PROBE.lock().unwrap().take() { probe.stop_voice(); }
            let probe = Arc::new(Media::default());
            *probe.endpoints.lock().unwrap() = (config["input"].as_str().map(str::to_owned), None);
            probe.mic.store(true, Ordering::Release);
            windows::audio(probe.clone(), json!({}));
            *MIC_PROBE.lock().unwrap() = Some(probe.clone());
            std::thread::spawn(move || {
                std::thread::sleep(std::time::Duration::from_secs(15));
                probe.stop_voice();
            });
        }
        #[cfg(windows)]
        "stopProbe" => {
            if let Some(probe) = MIC_PROBE.lock().unwrap().take() { probe.stop_voice(); }
        }
        "voice" => {
            #[cfg(windows)]
            if let Some(probe) = MIC_PROBE.lock().unwrap().take() { probe.stop_voice(); }
            media.stop_voice();
            let media = Arc::new(Media::default());
            #[cfg(windows)]
            { *media.endpoints.lock().unwrap() = (
                config["input"].as_str().map(str::to_owned),
                config["output"].as_str().map(str::to_owned)); }
            *MEDIA.lock().unwrap() = Some(media.clone());
            *media.voice_ticket.lock().unwrap() = config["ticket"].as_str().map(str::to_owned);
            media.voice_publisher.store(config["publisher"] == true, Ordering::Release);
            if let Some(task) = renewal::spawn(media.clone(), &config, false)? {
                *media.voice_renewal.lock().unwrap() = Some(task); native_renewal = true;
            }
            let client = media.clone();
            media.speaker.store(true, Ordering::Release);
            media.volume.store(80, Ordering::Release);
            *media.voice.lock().unwrap() = Some(RUNTIME.spawn(async move {
                if let Err(error) = audio::run(client.clone(), config).await {
                    if error
                        .downcast_ref::<moq_tokio::ConnectError>()
                        .is_some_and(moq_tokio::ConnectError::is_auth)
                    {
                        client.voice_denied.store(true, Ordering::Release);
                    }
                    client.connected.store(false, Ordering::Release);
                }
            }));
        }
        "controls" => {
            #[cfg(windows)]
            {
                *media.endpoints.lock().unwrap() = (
                    config["input"].as_str().map(str::to_owned),
                    config["output"].as_str().map(str::to_owned),
                );
            }
            media.mic.store(config["mic"] == true, Ordering::Release);
            media
                .speaker
                .store(config["speaker"] == true, Ordering::Release);
            media.volume.store(
                config["volume"].as_u64().unwrap_or(80).min(100) as u32,
                Ordering::Release,
            );
            if config["mic"] != true {
                media.capture.lock().unwrap().clear();
            }
            if config["speaker"] != true {
                media.output.lock().unwrap().clear();
            }
        }
        "screen" => {
            #[cfg(windows)]
            if config["publisher"] == true { config["codec"] = json!("avc"); }
            stop_screen();
            let media = Arc::new(Media {
                session: config["session"].as_i64().unwrap_or_default(),
                ..Media::default()
            });
            *media.screen_ticket.lock().unwrap() = config["ticket"].as_str().map(str::to_owned);
            media.screen_width.store(1920, Ordering::Release);
            media.screen_height.store(1080, Ordering::Release);
            media.screen_enabled.store(true, Ordering::Release);
            if let Some(task) = renewal::spawn(media.clone(), &config, true)? {
                *media.screen_renewal.lock().unwrap() = Some(task); native_renewal = true;
            }
            let client = media.clone();
            let (sender, receiver) = watch::channel(Vec::new());
            media.active.store(true, Ordering::Release);
            if config["publisher"] == true {
                media.publishing.store(true, Ordering::Release);
                *media.source.lock().unwrap() = Some(sender);
                #[cfg(windows)]
                windows::screen(media.clone(), config.clone());
            }
            *media.video.lock().unwrap() = Some(RUNTIME.spawn(async move {
                let _ = screen::run(client.clone(), config, receiver).await;
                client.publishing.store(false, Ordering::Release);
                client.screen_ready.store(false, Ordering::Release);
            }));
            *SCREEN.lock().unwrap() = Some(media);
        }
        "pause" => {
            if let Some(screen) = SCREEN.lock().unwrap().as_ref() {
                let paused = config["paused"] == true;
                screen.active.store(!paused, Ordering::Release);
                if paused {
                    if let Some(sender) = screen.source.lock().unwrap().as_ref() {
                        sender.send_replace(Vec::new());
                    }
                    screen.frame.lock().unwrap().take();
                }
            }
        }
        "stopVoice" => media.stop_voice(),
        "stopScreen" => stop_screen(),
        "stop" => {
            stop_screen();
            media.stop_voice();
            MEDIA.lock().unwrap().take();
        }
        "status" => {
            let screen = SCREEN.lock().unwrap().clone();
            let ready = screen.as_ref().is_some_and(|session| session.screen_ready.load(Ordering::Acquire));
            let ended = screen.as_ref().is_some_and(|session| session.video.lock().unwrap().as_ref().is_some_and(JoinHandle::is_finished));
            let size = screen.as_ref().and_then(|session| *session.dimensions.lock().unwrap());
            let mut state = json!({"connected":media.connected.load(Ordering::Acquire),"voiceDenied":media.voice_denied.load(Ordering::Acquire),"voicePublisher":media.voice_publisher.load(Ordering::Acquire),
                    "inputMissing":media.input_missing.load(Ordering::Acquire),
                    "outputMissing":media.output_missing.load(Ordering::Acquire),
                    "screen":ready,"screenDenied":screen.as_ref().is_some_and(|s|s.screen_denied.load(Ordering::Acquire)),"screenEnded":ended,"size":size,"levels":*media.levels.lock().unwrap(),"rtt":media.rtt.load(Ordering::Relaxed),
                    "captureFrames":media.capture_frames.load(Ordering::Relaxed),
                    "sentFrames":media.sent_frames.load(Ordering::Relaxed),
                    "receivedFrames":media.received_frames.load(Ordering::Relaxed),
                    "relayFailures":media.relay_failures.load(Ordering::Relaxed)});
            #[cfg(windows)]
            {
                state["input"] = media.input_health.snapshot();
                state["output"] = media.output_health.snapshot();
                if let Some(probe) = MIC_PROBE.lock().unwrap().as_ref() {
                    state["probe"] = probe.input_health.snapshot();
                }
            }
            return Ok(state);
        }
        _ => anyhow::bail!("unknown action"),
    }
    Ok(json!({"ok":true,"nativeRenewal":native_renewal}))
}

#[no_mangle]
unsafe extern "C" fn watchto_command(input: *const c_char) -> *mut c_char {
    let result = serde_json::from_slice(CStr::from_ptr(input).to_bytes())
        .ok()
        .and_then(|command| control(command).ok())
        .unwrap_or_else(|| json!({"ok":false}));
    CString::new(result.to_string()).unwrap().into_raw()
}
#[no_mangle]
unsafe extern "C" fn watchto_free(input: *mut c_char) {
    drop(CString::from_raw(input));
}
#[no_mangle]
unsafe extern "C" fn watchto_frame(buffer: *mut u8, capacity: usize) -> usize {
    let Some(media) = SCREEN.lock().unwrap().clone() else {
        return 0;
    };
    let Some(frame) = media.frame.lock().unwrap().take() else {
        return 0;
    };
    if frame.len() > capacity {
        return 0;
    }
    std::ptr::copy_nonoverlapping(frame.as_ptr(), buffer, frame.len());
    frame.len()
}

// The native Windows renderer consumes directly from this session's latest
// slot. A retiring decoder must never steal frames from a newly joined room.
#[no_mangle]
unsafe extern "C" fn watchto_screen_frame(buffer: *mut u8, capacity: usize, session: i64) -> usize {
    let Some(media) = SCREEN.lock().unwrap().clone() else { return 0; };
    if media.session != session || !media.active.load(Ordering::Acquire) || media.publishing.load(Ordering::Acquire) { return 0; }
    let Some(frame) = media.frame.lock().unwrap().take() else { return 0; };
    if frame.len() > capacity || buffer.is_null() { return 0; }
    std::ptr::copy_nonoverlapping(frame.as_ptr(), buffer, frame.len());
    frame.len()
}

#[cfg(target_os = "android")]
mod android {
    use super::*;
    use jni::{
        objects::{JByteArray, JClass, JShortArray},
        JNIEnv,
    };
    #[no_mangle]
    extern "system" fn Java_app_watchto_watchto_PartyMedia_capture(
        env: JNIEnv,
        _class: JClass,
        input: JShortArray,
    ) {
        if let Some(media) = MEDIA.lock().unwrap().as_ref() {
            let mut pcm = vec![0; 960];
            if env.get_short_array_region(&input, 0, &mut pcm).is_ok() {
                media.push(pcm);
            }
        }
    }
    #[no_mangle]
    extern "system" fn Java_app_watchto_watchto_PartyMedia_render(
        env: JNIEnv,
        _class: JClass,
        output: JShortArray,
    ) {
        if let Some(media) = MEDIA.lock().unwrap().as_ref() {
            let samples = media.output.lock().unwrap().pop_front();
            let _ = env.set_short_array_region(&output, 0, samples.as_deref().unwrap_or(&[0; 960]));
        }
    }
    #[no_mangle]
    extern "system" fn Java_app_watchto_watchto_PartyMedia_picture(
        env: JNIEnv,
        _class: JClass,
        session: i64,
        input: JByteArray,
    ) {
        if let Some(media) = SCREEN.lock().unwrap().as_ref() {
            if media.session != session || !media.active.load(Ordering::Acquire) {
                return;
            }
            if let Ok(frame) = env.convert_byte_array(input) {
                media.send_frame(frame);
            }
        }
    }
}
