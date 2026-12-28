pub mod audio;
#[cfg(any(windows, test))]
mod audio_rate;
mod managed;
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

#[derive(Default)]
struct Media {
    #[cfg(windows)]
    endpoints: Mutex<(Option<String>, Option<String>)>,
    session: i64,
    dimensions: Mutex<Option<[u32; 2]>>,
    voice_tokens: Mutex<Option<moq_net::auth::Tokens>>,
    screen_tokens: Mutex<Option<moq_net::auth::Tokens>>,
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
    screen_ready: AtomicBool,
}

impl Media {
    fn stop_voice(&self) {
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

fn control(config: Value) -> anyhow::Result<Value> {
    let media = MEDIA
        .lock()
        .unwrap()
        .get_or_insert_with(|| Arc::new(Media::default()))
        .clone();
    match config["action"].as_str().unwrap_or_default() {
        "renewVoice" | "renewScreen" => {
            let screen;
            let slot = if config["action"] == "renewVoice" {
                &media.voice_tokens
            } else {
                screen = SCREEN.lock().unwrap().clone().ok_or_else(|| anyhow::anyhow!("inactive screen"))?;
                &screen.screen_tokens
            };
            let tokens = slot.lock().unwrap();
            let tokens = tokens
                .as_ref()
                .ok_or_else(|| anyhow::anyhow!("inactive connection"))?;
            tokens.set(vec![config["ticket"]
                .as_str()
                .unwrap_or_default()
                .parse()?]);
            return Ok(json!({"renewed":true}));
        }
        #[cfg(windows)]
        "devices" => return Ok(windows::devices()),
        "voice" => {
            media.stop_voice();
            let media = Arc::new(Media::default());
            *MEDIA.lock().unwrap() = Some(media.clone());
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
            stop_screen();
            let media = Arc::new(Media {
                session: config["session"].as_i64().unwrap_or_default(),
                ..Media::default()
            });
            let client = media.clone();
            let (sender, receiver) = watch::channel(Vec::new());
            media.active.store(true, Ordering::Release);
            if config["publisher"] == true {
                media.publishing.store(true, Ordering::Release);
                *media.source.lock().unwrap() = Some(sender);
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
            let size = screen.and_then(|session| *session.dimensions.lock().unwrap());
            return Ok(
                json!({"connected":media.connected.load(Ordering::Acquire),"voiceDenied":media.voice_denied.load(Ordering::Acquire),
                    "inputMissing":media.input_missing.load(Ordering::Acquire),
                    "outputMissing":media.output_missing.load(Ordering::Acquire),
                    "screen":ready,"screenEnded":ended,"size":size,"levels":*media.levels.lock().unwrap(),"rtt":media.rtt.load(Ordering::Relaxed)}),
            )
        }
        _ => anyhow::bail!("unknown action"),
    }
    Ok(json!({"ok":true}))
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
