use super::*;
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use std::{thread, time::Duration};
use windows_sys::Win32::{Graphics::Gdi::*, UI::WindowsAndMessaging::*};

pub(super) fn audio(media: Arc<Media>, config: Value) {
    thread::spawn(move || {
        if open_audio(media.clone(), config).is_err() {
            media.connected.store(false, Ordering::Release);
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

fn open_audio(media: Arc<Media>, config: Value) -> anyhow::Result<()> {
    let host = cpal::default_host();
    let output = host
        .output_devices()?
        .find(|device| device.name().ok().as_deref() == config["output"].as_str())
        .or_else(|| host.default_output_device())
        .ok_or_else(|| anyhow::anyhow!("speaker"))?;
    let stream = cpal::StreamConfig {
        channels: 2,
        sample_rate: cpal::SampleRate(48000),
        buffer_size: cpal::BufferSize::Default,
    };
    let sink = media.clone();
    let mut pending = VecDeque::<i16>::new();
    let playback = output.build_output_stream(
        &stream,
        move |data: &mut [f32], _| {
            for pair in data.chunks_mut(2) {
                if pending.is_empty() {
                    if let Some(frame) = sink.output.lock().unwrap().pop_front() {
                        pending.extend(frame);
                    }
                }
                pair.fill(pending.pop_front().unwrap_or_default() as f32 / 32768.0);
            }
        },
        |_| {},
        None,
    )?;
    playback.play()?;
    let mut capture = None;
    while media.connected.load(Ordering::Acquire) {
        if media.mic.load(Ordering::Acquire) && capture.is_none() {
            let input = host
                .input_devices()?
                .find(|device| device.name().ok().as_deref() == config["input"].as_str())
                .or_else(|| host.default_input_device())
                .ok_or_else(|| anyhow::anyhow!("mic"))?;
            let channels = input.default_input_config()?.channels();
            let source = media.clone();
            let mut frame = Vec::with_capacity(960);
            let recording = input.build_input_stream(
                &cpal::StreamConfig {
                    channels,
                    ..stream.clone()
                },
                move |data: &[f32], _| {
                    for chunk in data.chunks(channels as usize) {
                        frame.push((chunk[0] * 32767.0) as i16);
                        if frame.len() == 960 {
                            source.push(std::mem::replace(&mut frame, Vec::with_capacity(960)));
                        }
                    }
                },
                |_| {},
                None,
            )?;
            recording.play()?;
            capture = Some(recording);
        } else if !media.mic.load(Ordering::Acquire) {
            capture = None;
        }
        thread::sleep(Duration::from_millis(20));
    }
    Ok(())
}

pub(super) fn screen(media: Arc<Media>, _config: Value) {
    thread::spawn(move || {
        while media.publishing.load(Ordering::Acquire) {
            if media.active.load(Ordering::Acquire) {
                if let Some(jpeg) = unsafe { desktop() } {
                    media.send_frame(jpeg);
                }
            }
            thread::sleep(Duration::from_millis(100));
        }
    });
}

unsafe fn desktop() -> Option<Vec<u8>> {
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
    Some(jpeg)
}
