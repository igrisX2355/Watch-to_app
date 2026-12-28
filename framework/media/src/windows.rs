use super::*;
use super::audio_rate::RateConverter;
use super::voice_transport::FRAME_SAMPLES;
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, Sample, SampleFormat, SizedSample};
use std::{thread, time::{Duration, Instant}};
use windows_sys::Win32::{Graphics::Gdi::*, UI::WindowsAndMessaging::*};

pub(super) fn audio(media: Arc<Media>, mut config: Value) {
    thread::spawn(move || {
        let mut playback = Endpoint::default();
        let mut capture = Endpoint::default();
        while media.connected.load(Ordering::Acquire) && !media.retired.load(Ordering::Acquire) {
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

pub(super) fn screen(media: Arc<Media>, _config: Value) {
    thread::spawn(move || {
        while media.publishing.load(Ordering::Acquire) {
            if media.active.load(Ordering::Acquire) {
                if let Some((jpeg, size)) = unsafe { desktop() } {
                    *media.dimensions.lock().unwrap() = Some(size);
                    media.send_frame(jpeg);
                }
            }
            thread::sleep(Duration::from_millis(100));
        }
    });
}

unsafe fn desktop() -> Option<(Vec<u8>, [u32; 2])> {
    let width = GetSystemMetrics(SM_CXSCREEN);
    let height = GetSystemMetrics(SM_CYSCREEN);
    if width <= 0 || height <= 0 {
        return None;
    }
    let scale = 1.0f32
        .min(1920.0 / width.max(height) as f32)
        .min(1080.0 / width.min(height) as f32);
    let columns = (width as f32 * scale).round().max(1.0) as i32;
    let rows = (height as f32 * scale).round().max(1.0) as i32;
    let source = GetDC(std::ptr::null_mut());
    let destination = CreateCompatibleDC(source);
    let bitmap = CreateCompatibleBitmap(source, columns, rows);
    let previous = SelectObject(destination, bitmap);
    let copied = StretchBlt(
        destination,
        0,
        0,
        columns,
        rows,
        source,
        0,
        0,
        width,
        height,
        SRCCOPY,
    );
    SelectObject(destination, previous);
    let mut info: BITMAPINFO = std::mem::zeroed();
    info.bmiHeader.biSize = std::mem::size_of::<BITMAPINFOHEADER>() as u32;
    info.bmiHeader.biWidth = columns;
    info.bmiHeader.biHeight = -rows;
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    let mut pixels = vec![0u8; (rows * columns * 4) as usize];
    let read = GetDIBits(
        destination,
        bitmap,
        0,
        rows as u32,
        pixels.as_mut_ptr().cast(),
        &mut info,
        DIB_RGB_COLORS,
    );
    DeleteObject(bitmap);
    DeleteDC(destination);
    ReleaseDC(std::ptr::null_mut(), source);
    if copied == 0 || read != rows {
        return None;
    }
    let mut jpeg = Vec::new();
    jpeg_encoder::Encoder::new(&mut jpeg, 65)
        .encode(
            &pixels,
            columns as u16,
            rows as u16,
            jpeg_encoder::ColorType::Bgra,
        )
        .ok()?;
    Some((jpeg, [columns as u32, rows as u32]))
}
