use super::*;
use super::audio_rate::RateConverter;
use super::voice_transport::FRAME_SAMPLES;
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, SampleFormat, SizedSample};
use std::{thread, time::{Duration, Instant}};


pub(super) fn audio(media: Arc<Media>, _config: Value) {
    // An output device opening slowly must never prevent microphone capture.
    for input in [true, false] {
        let media = media.clone();
        thread::spawn(move || {
            let mut endpoint = Endpoint::default();
            let mut previous: Option<String> = None;
            while !media.retired.load(Ordering::Acquire) && !media.voice_denied.load(Ordering::Acquire) {
                let selected = {
                    let endpoints = media.endpoints.lock().unwrap();
                    if input { endpoints.0.clone() } else { endpoints.1.clone() }
                };
                if selected != previous {
                    endpoint = Endpoint::default();
                    previous = selected.clone();
                    if input { media.capture.lock().unwrap().clear(); }
                    else { media.output.lock().unwrap().clear(); }
                }
                let enabled = if input { &media.mic } else { &media.speaker };
                let missing = if input { &media.input_missing } else { &media.output_missing };
                let health = if input { &media.input_health } else { &media.output_health };
                endpoint.update(enabled.load(Ordering::Acquire), missing, health,
                    |failure| open_audio(&media, selected.as_deref(), input, failure));
                thread::sleep(Duration::from_millis(50));
            }
            if input { media.input_health.state("off"); }
            else { media.output_health.state("off"); }
        });
    }
}

#[cfg(test)]
mod endpoint_tests {
    use super::*;
    #[test]
    fn failure_is_observable_retries_are_bounded_and_disable_clears_missing() {
        let mut endpoint = Endpoint::default();
        let missing = AtomicBool::new(false);
        let health = super::super::endpoint_health::Health::default();
        endpoint.update(true, &missing, &health,
            |_| Err(stage("build", "HRESULT 0x80070005").into()));
        assert!(missing.load(Ordering::Acquire));
        assert_eq!(health.snapshot()["category"], "ACCESS_DENIED");
        assert_eq!(health.snapshot()["stage"], "build");
        endpoint.update(true, &missing, &health, |_| panic!("retry loop must back off"));
        endpoint.update(false, &missing, &health, |_| panic!("disabled input must not open"));
        assert!(!missing.load(Ordering::Acquire));
        assert_eq!(health.snapshot()["phase"], "off");
    }
}

pub(super) fn devices() -> Value {
    let host = cpal::default_host();
    let input: Vec<_> = host
        .input_devices()
        .into_iter()
        .flatten()
        .filter_map(|device| device.name().ok())
        .collect();
    let output: Vec<_> = host
        .output_devices()
        .into_iter()
        .flatten()
        .filter_map(|device| device.name().ok())
        .collect();
    json!({"inputs":input,"outputs":output})
}

#[derive(Default)]
struct Endpoint {
    stream: Option<cpal::Stream>,
    failed: Arc<AtomicBool>,
    retry: Option<Instant>,
}

impl Endpoint {
    fn update(&mut self, enabled: bool, missing: &AtomicBool, health: &super::endpoint_health::Health,
        open: impl FnOnce(Arc<AtomicBool>) -> anyhow::Result<cpal::Stream>) {
        if !enabled {
            self.stream = None;
            self.retry = None;
            missing.store(false, Ordering::Release);
            health.state("off");
            return;
        }
        if self.failed.swap(false, Ordering::AcqRel) {
            self.stream = None;
        }
        if self.stream.is_some() || self.retry.is_some_and(|time| time > Instant::now()) {
            return;
        }
        self.failed = Arc::new(AtomicBool::new(false));
        health.state("opening");
        self.stream = match open(self.failed.clone()) {
            Ok(stream) => { health.state("running"); Some(stream) }
            Err(error) => {
                let stage = error.downcast_ref::<EndpointError>().map_or("open", |e| e.stage);
                health.error(stage, &format!("{error:?}"));
                None
            }
        };
        missing.store(self.stream.is_none(), Ordering::Release);
        self.retry = Some(Instant::now() + Duration::from_secs(1));
    }
}

#[derive(Debug)]
struct EndpointError { stage: &'static str, detail: String }
impl std::fmt::Display for EndpointError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { write!(f, "{}: {}", self.stage, self.detail) }
}
impl std::error::Error for EndpointError {}
fn stage(stage: &'static str, error: impl std::fmt::Display) -> EndpointError { EndpointError { stage, detail: error.to_string() } }

fn open_audio(media: &Arc<Media>, name: Option<&str>, input: bool, failed: Arc<AtomicBool>) -> anyhow::Result<cpal::Stream> {
    let host = cpal::default_host();
    let device = match (input, name) {
        (true, None) => host.default_input_device(),
        (false, None) => host.default_output_device(),
        (true, Some(_)) => host.input_devices().map_err(|e| stage("enumerate", e))?.find(|device| device.name().ok().as_deref() == name),
        (false, Some(_)) => host.output_devices().map_err(|e| stage("enumerate", e))?.find(|device| device.name().ok().as_deref() == name),
    }.ok_or_else(|| stage("select", "audio endpoint unavailable"))?;
    let format = if input { device.default_input_config().map_err(|e| stage("format", e))? } else { device.default_output_config().map_err(|e| stage("format", e))? };
    let settings = format.config();
    let health = if input { &media.input_health } else { &media.output_health };
    health.configured(settings.sample_rate.0, settings.channels, &format.sample_format().to_string(), name.is_none());
    anyhow::ensure!(settings.channels > 0 && (8000..=384000).contains(&settings.sample_rate.0));
    let stream = match format.sample_format() {
        SampleFormat::F32 => build_stream::<f32>,
        SampleFormat::F64 => build_stream::<f64>,
        SampleFormat::I16 => build_stream::<i16>,
        SampleFormat::U16 => build_stream::<u16>,
        SampleFormat::I32 => build_stream::<i32>,
        SampleFormat::U32 => build_stream::<u32>,
        SampleFormat::I64 => build_stream::<i64>,
        SampleFormat::U64 => build_stream::<u64>,
        SampleFormat::I8 => build_stream::<i8>,
        SampleFormat::U8 => build_stream::<u8>,
        _ => anyhow::bail!("unsupported device sample format"),
    }(&device, &settings, media.clone(), input, failed).map_err(|e| stage("build", e))?;
    stream.play().map_err(|e| stage("start", e))?;
    Ok(stream)
}

fn build_stream<SampleType>(device: &cpal::Device, settings: &cpal::StreamConfig,
    media: Arc<Media>, input: bool, failed: Arc<AtomicBool>) -> Result<cpal::Stream, cpal::BuildStreamError>
where SampleType: SizedSample + FromSample<f32>, f32: FromSample<SampleType> {
    let channels = usize::from(settings.channels);
    let rate = settings.sample_rate.0;
    let errors = media.clone();
    let on_error = move |error: cpal::StreamError| {
        let health = if input { &errors.input_health } else { &errors.output_health };
        health.error("callback", &error.to_string());
        failed.store(true, Ordering::Release);
    };
    if input {
        let mut converter = RateConverter::new(rate, 48000);
        let mut frame = Vec::with_capacity(FRAME_SAMPLES);
        device.build_input_stream(settings, move |data: &[SampleType], _| {
            media.input_health.callbacks.fetch_add(1, Ordering::Relaxed);
            let peak = data.iter().map(|sample| sample.to_sample::<f32>().abs()).fold(0.0_f32, f32::max);
            media.input_health.level.store((peak.clamp(0., 1.) * 1000000.) as u32, Ordering::Relaxed);
            if !media.mic.load(Ordering::Acquire) {
                frame.clear();
                return;
            }
            for samples in data.chunks_exact(channels) {
                let mono = samples.iter().map(|sample| sample.to_sample::<f32>()).sum::<f32>() / channels as f32;
                converter.push(mono, |value| {
                    frame.push((value * 32768.0) as i16);
                    if frame.len() == FRAME_SAMPLES {
                        media.push(std::mem::replace(&mut frame, Vec::with_capacity(FRAME_SAMPLES)));
                    }
                });
            }
        }, on_error, None)
    } else {
        let mut converter = RateConverter::new(48000, rate);
        let mut pending = VecDeque::with_capacity(rate as usize / 50 + 1);
        device.build_output_stream(settings, move |data: &mut [SampleType], _| {
            media.output_health.callbacks.fetch_add(1, Ordering::Relaxed);
            data.fill(SampleType::EQUILIBRIUM);
            if !media.speaker.load(Ordering::Acquire) {
                pending.clear();
                return;
            }
            for samples in data.chunks_exact_mut(channels) {
                if pending.is_empty() {
                    let frame = media.output.lock().unwrap().pop_front();
                    let Some(frame) = frame else { break };
                    for sample in frame {
                        converter.push(sample as f32 / 32768.0, |value| pending.push_back(value));
                    }
                }
                samples.fill(SampleType::from_sample(pending.pop_front().unwrap_or_default()));
            }
        }, on_error, None)
    }
}


/// Load the existing bundled GStreamer controller only when capture is enabled.
/// Callback memory is borrowed only until comparison_capture_close joins its worker.
pub(super) fn screen(media: Arc<Media>, _config: Value) {
    thread::spawn(move || {
        if unsafe { hardware_screen(&media) }.is_err() {
            media.capture_failed.store(true, Ordering::Release);
            media.publishing.store(false, Ordering::Release);
            media.screen_ready.store(false, Ordering::Release);
        }
    });
}
extern "C" fn picture(context: usize, data: *const u8, length: usize) -> bool {
    let media = unsafe { &*(context as *const Media) };
    if !media.publishing.load(Ordering::Acquire) { return false; }
    if !data.is_null() && (25..=2_000_000).contains(&length) && media.active.load(Ordering::Acquire) {
        media.send_frame(unsafe { std::slice::from_raw_parts(data, length) }.to_vec());
    }
    true
}
unsafe fn hardware_screen(media: &Arc<Media>) -> anyhow::Result<()> {
    use windows_sys::Win32::{System::LibraryLoader::*, Foundation::FreeLibrary};
    use std::os::windows::ffi::OsStrExt;
    type Open = unsafe extern "C" fn(usize, extern "C" fn(usize, *const u8, usize)->bool)->*mut std::ffi::c_void;
    type Status = unsafe extern "C" fn(*const std::ffi::c_void)->u8;
    type Close = unsafe extern "C" fn(*mut std::ffi::c_void);
    let executable = std::env::current_exe()?;
    let bin = executable.parent().ok_or_else(|| anyhow::anyhow!("application directory"))?.join("gst/bin");
    let wide = |path: &std::path::Path| path.as_os_str().encode_wide().chain(Some(0)).collect::<Vec<u16>>();
    let plugin = bin.parent().unwrap().join("lib/gstreamer-1.0");
    std::env::set_var("GST_PLUGIN_SYSTEM_PATH_1_0", plugin);
    std::env::set_var("GST_PLUGIN_PATH_1_0", "");
    std::env::set_var("GST_REGISTRY_FORK", "no");
    let cookie = AddDllDirectory(wide(&bin).as_ptr());
    let library = LoadLibraryExW(wide(&bin.join("watchto_comparison.dll")).as_ptr(), std::ptr::null_mut(),
        LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    if !cookie.is_null() { RemoveDllDirectory(cookie); }
    anyhow::ensure!(!library.is_null(), "screen capture runtime unavailable");
    let result = (|| {
        let open: Open = std::mem::transmute(GetProcAddress(library, b"comparison_capture_open\0".as_ptr()).ok_or_else(|| anyhow::anyhow!("capture entry point"))?);
        let status: Status = std::mem::transmute(GetProcAddress(library, b"comparison_capture_status\0".as_ptr()).ok_or_else(|| anyhow::anyhow!("capture status entry point"))?);
        let close: Close = std::mem::transmute(GetProcAddress(library, b"comparison_capture_close\0".as_ptr()).ok_or_else(|| anyhow::anyhow!("capture close entry point"))?);
        let capture = open(Arc::as_ptr(media) as usize, picture);
        anyhow::ensure!(!capture.is_null(), "capture unavailable");
        let mut failed = false;
        while media.publishing.load(Ordering::Acquire) {
            if status(capture) == 2 { failed = true; break; }
            thread::sleep(Duration::from_millis(50));
        }
        close(capture);
        anyhow::ensure!(!failed, "60 fps hardware AVC capture unavailable");
        Ok(())
    })();
    FreeLibrary(library);
    result
}
