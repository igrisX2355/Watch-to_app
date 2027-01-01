use super::*;
use super::audio_rate::RateConverter;
use super::voice_transport::FRAME_SAMPLES;
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, Sample, SampleFormat, SizedSample};
use std::{thread, time::{Duration, Instant}};


pub(super) fn audio(media: Arc<Media>, mut config: Value) {
    thread::spawn(move || {
        let mut playback = Endpoint::default();
        let mut capture = Endpoint::default();
        while !media.retired.load(Ordering::Acquire) && !media.voice_denied.load(Ordering::Acquire) {
            {
                let selected = media.endpoints.lock().unwrap();
                if config["input"].as_str() != selected.0.as_deref() {
                    capture = Endpoint::default();
                    config["input"] = json!(selected.0);
                    media.capture.lock().unwrap().clear();
                }
                if config["output"].as_str() != selected.1.as_deref() {
                    playback = Endpoint::default();
                    config["output"] = json!(selected.1);
                    media.output.lock().unwrap().clear();
                }
            }
            playback.update(media.speaker.load(Ordering::Acquire), &media.output_missing,
                |failure| open_audio(&media, &config, false, failure));
            capture.update(media.mic.load(Ordering::Acquire), &media.input_missing,
                |failure| open_audio(&media, &config, true, failure));
            thread::sleep(Duration::from_millis(50));
        }
    });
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
    fn update(&mut self, enabled: bool, missing: &AtomicBool,
        open: impl FnOnce(Arc<AtomicBool>) -> anyhow::Result<cpal::Stream>) {
        if !enabled {
            self.stream = None;
            self.retry = None;
            missing.store(false, Ordering::Release);
            return;
        }
        if self.failed.swap(false, Ordering::AcqRel) {
            self.stream = None;
        }
        if self.stream.is_some() || self.retry.is_some_and(|time| time > Instant::now()) {
            return;
        }
        self.failed = Arc::new(AtomicBool::new(false));
        self.stream = open(self.failed.clone()).ok();
        missing.store(self.stream.is_none(), Ordering::Release);
        self.retry = Some(Instant::now() + Duration::from_secs(1));
    }
}

fn open_audio(media: &Arc<Media>, config: &Value, input: bool, failed: Arc<AtomicBool>) -> anyhow::Result<cpal::Stream> {
    let host = cpal::default_host();
    let name = config[if input { "input" } else { "output" }].as_str();
    let device = match (input, name) {
        (true, None) => host.default_input_device(),
        (false, None) => host.default_output_device(),
        (true, Some(_)) => host.input_devices()?.find(|device| device.name().ok().as_deref() == name),
        (false, Some(_)) => host.output_devices()?.find(|device| device.name().ok().as_deref() == name),
    }.ok_or_else(|| anyhow::anyhow!("audio endpoint unavailable"))?;
    let format = if input { device.default_input_config()? } else { device.default_output_config()? };
    let settings = format.config();
    anyhow::ensure!(settings.channels > 0 && (8000..=384000).contains(&settings.sample_rate.0));
    let stream = match format.sample_format() {
        SampleFormat::F32 => build_stream::<f32>,
        SampleFormat::F64 => build_stream::<f64>,
        SampleFormat::I16 => build_stream::<i16>,
        SampleFormat::U16 => build_stream::<u16>,
        SampleFormat::I32 => build_stream::<i32>,
        _ => anyhow::bail!("unsupported device sample format"),
    }(&device, &settings, media.clone(), input, failed)?;
    stream.play()?;
    Ok(stream)
}

fn build_stream<SampleType>(device: &cpal::Device, settings: &cpal::StreamConfig,
    media: Arc<Media>, input: bool, failed: Arc<AtomicBool>) -> Result<cpal::Stream, cpal::BuildStreamError>
where SampleType: SizedSample + FromSample<f32>, f32: FromSample<SampleType> {
    let channels = usize::from(settings.channels);
    let rate = settings.sample_rate.0;
    let on_error = move |_| failed.store(true, Ordering::Release);
    if input {
        let mut converter = RateConverter::new(rate, 48000);
        let mut frame = Vec::with_capacity(FRAME_SAMPLES);
        device.build_input_stream(settings, move |data: &[SampleType], _| {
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
