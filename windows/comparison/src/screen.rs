//! Screen access units stay framed from the relay's latest slot to appsrc.
//! No HTTP/TCP byte queue, Dart frame timer, or VOD buffering is involved.
use super::{pipeline, Control, Source, Status, Target};
use gst::{prelude::*, ClockTime, MessageView, State};
use std::{sync::{mpsc, Arc}, time::{Duration, Instant}};

const MAX_PACKET: usize = 2_000_000;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Format { Avc(u16, u16), Jpeg }

fn packet(bytes: &[u8]) -> Option<(Format, &[u8])> {
    if bytes.len() > MAX_PACKET { return None; }
    if bytes.starts_with(&[0xff, 0xd8]) { return Some((Format::Jpeg, bytes)); }
    if bytes.len() <= 24 || &bytes[..4] != b"WTA1" || bytes[20..24] != 1u32.to_be_bytes() { return None; }
    let width = u16::from_be_bytes(bytes[4..6].try_into().ok()?);
    let height = u16::from_be_bytes(bytes[6..8].try_into().ok()?);
    if !(1..=4096).contains(&width) || !(1..=4096).contains(&height) { return None; }
    Some((Format::Avc(width, height), &bytes[24..]))
}

fn caps(format: Format) -> gst::Caps {
    match format {
        Format::Avc(width, height) => gst::Caps::builder("video/x-h264")
            .field("stream-format", "byte-stream").field("alignment", "au")
            .field("width", i32::from(width)).field("height", i32::from(height)).build(),
        Format::Jpeg => gst::Caps::builder("image/jpeg").build(),
    }
}

fn input() -> gst_app::AppSrc {
    gst_app::AppSrc::builder().is_live(true).format(gst::Format::Time)
        .block(false).max_buffers(1).max_bytes(MAX_PACKET as u64)
        .leaky_type(gst_app::AppLeakyType::Downstream).build()
}

#[cfg(windows)]
fn reader(session: i64) -> Result<impl FnMut(&mut [u8]) -> usize, &'static str> {
    // PartyMedia owns this loaded module for the process lifetime. Borrow its
    // handle rather than loading an unrelated DLL through the system PATH.
    #[link(name = "kernel32")]
    extern "system" {
        fn GetModuleHandleW(name: *const u16) -> *mut std::ffi::c_void;
        fn GetProcAddress(module: *mut std::ffi::c_void, name: *const u8) -> *mut std::ffi::c_void;
    }
    type Read = unsafe extern "C" fn(*mut u8, usize, i64) -> usize;
    let name: Vec<u16> = "watchto_media.dll\0".encode_utf16().collect();
    let read: Read = unsafe {
        let module = GetModuleHandleW(name.as_ptr());
        if module.is_null() { return Err("RUNTIME"); }
        let symbol = GetProcAddress(module, c"watchto_screen_frame".as_ptr().cast());
        if symbol.is_null() { return Err("RUNTIME"); }
        std::mem::transmute(symbol)
    };
    Ok(move |buffer: &mut [u8]| unsafe { read(buffer.as_mut_ptr(), buffer.len(), session) })
}

pub(super) fn run(source: Source, rx: mpsc::Receiver<Control>, status: &Status, target: Arc<Target>) -> Result<(), &'static str> {
    if source.uri != "watchto://screen" { return Err("DENIED"); }
    #[cfg(windows)]
    { run_with_reader(rx, status, target, false, reader(source.screen_session)?) }
    #[cfg(not(windows))]
    { let _ = (source.screen_session, rx, status, target); Err("RUNTIME") }
}

#[cfg(any(windows, test))]
fn run_with_reader(rx: mpsc::Receiver<Control>, status: &Status, target: Arc<Target>, software: bool, mut read: impl FnMut(&mut [u8]) -> usize) -> Result<(), &'static str> {
    let opened = Instant::now();
    let adapter = target.adapter;
    let sink = pipeline::video_sink(target, status, software, opened)?;
    let frames = sink.by_name("frames").ok_or("RENDERER")?;
    frames.set_property("sync", false);
    frames.set_property("qos", false);
    frames.set_property("max-buffers", 1u32);
    frames.set_property("drop", true);
    let stats = status.clone();
    frames.static_pad("sink").ok_or("PAD")?.add_probe(gst::PadProbeType::BUFFER, move |_, info| {
        if let Some(pts) = info.buffer().and_then(|buffer| buffer.pts()) {
            stats.lock().unwrap().screen_decode_ms = Some((opened.elapsed().as_millis() as u64).saturating_sub(pts.mseconds()));
        }
        gst::PadProbeReturn::Ok
    });
    let input = input();
    let decoder = gst::ElementFactory::make("decodebin3").build().map_err(|_| "PLUGIN")?;
    let guard = pipeline::Pipeline(gst::Pipeline::new());
    let pipeline = &guard.0;
    pipeline.add_many([input.upcast_ref(), &decoder, sink.upcast_ref()]).map_err(|_| "OPEN")?;
    input.link(&decoder).map_err(|_| "OPEN")?;
    decoder.connect_pad_added(move |_, pad| {
        if let Some(dest) = sink.static_pad("sink") { if !dest.is_linked() { let _ = pad.link(&dest); } }
    });
    #[cfg(windows)]
    pipeline::set_adapter(pipeline, adapter)?;
    #[cfg(not(windows))]
    let _ = adapter;
    let stats = status.clone();
    pipeline.connect_deep_element_added(move |_, _, child| {
        if let Some(factory) = child.factory() {
            if matches!(factory.name().as_str(), "queue" | "multiqueue") {
                // decodebin's internal queues must back-pressure the leaky
                // appsrc instead of accumulating seconds of encoded video.
                child.set_property("max-size-buffers", 1u32);
                child.set_property("max-size-bytes", 0u32);
                child.set_property("max-size-time", 0u64);
            }
            if factory.klass().contains("Decoder/Video") || factory.klass().contains("Video/Decoder") {
                stats.lock().unwrap().decoder = factory.name().to_string();
            }
        }
        if child.find_property("low-latency").is_some() { child.set_property("low-latency", true); }
    });
    let bus = pipeline.bus().ok_or("RUNTIME")?;
    pipeline.set_state(State::Playing).map_err(|_| "OPEN")?;
    let mut bytes = vec![0; MAX_PACKET];
    let mut format = None;
    let mut playing = true;
    loop {
        match rx.recv_timeout(Duration::from_millis(4)) {
            Ok(control) => {
                if playing != control.playing {
                    pipeline.set_state(if control.playing { State::Playing } else { State::Paused }).map_err(|_| "OPEN")?;
                    playing = control.playing;
                }
            }
            Err(mpsc::RecvTimeoutError::Disconnected) => return Ok(()),
            Err(_) => {}
        }
        if playing {
            let length = read(&mut bytes);
            if length <= bytes.len() {
                if let Some((next, payload)) = packet(&bytes[..length]) {
                    if format != Some(next) { input.set_caps(Some(&caps(next))); format = Some(next); }
                    let mut buffer = gst::Buffer::from_mut_slice(payload.to_vec());
                    buffer.get_mut().unwrap().set_pts(ClockTime::from_nseconds(opened.elapsed().as_nanos() as u64));
                    input.push_buffer(buffer).map_err(|_| "DECODER")?;
                }
            }
        }
        for message in bus.iter() {
            match message.view() {
                MessageView::Error(_) => return Err("DECODER"),
                MessageView::Eos(_) => return Err("TRANSPORT"),
                _ => {}
            }
        }
        let mut state = status.lock().unwrap();
        state.phase = "screen";
        state.ready = state.rendered > 0;
        state.playing = state.ready && playing;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn native_receiver_decodes_independent_avc_and_legacy_jpeg() {
        gst::init().unwrap();
        extern "C" fn present(_: usize, _: *mut std::ffi::c_void, _: u32, width: u32, height: u32) -> bool {
            (width, height) == (320, 180)
        }
        extern "C" fn release(_: usize) {}
        let avc = crate::capture::packet(320, 180, 1, include_bytes!("../../../test/fixtures/screen-320x180.h264")).unwrap();
        for bytes in [&avc[..], &include_bytes!("../../../test/fixtures/screen-320x180.jpg")[..]] {
            let status = Status::default();
            let snapshot = status.clone();
            let bytes = bytes.to_vec();
            let (tx, rx) = mpsc::channel();
            let worker = std::thread::spawn(move || {
                let target = Arc::new(Target { adapter: 0, context: 0, present, release });
                run_with_reader(rx, &snapshot, target, true, |output| {
                    output[..bytes.len()].copy_from_slice(&bytes); bytes.len()
                })
            });
            let start = Instant::now();
            while status.lock().unwrap().rendered < 20 {
                if worker.is_finished() { panic!("screen decoder: {:?}", worker.join()); }
                assert!(start.elapsed() < Duration::from_secs(5), "screen did not render");
                std::thread::sleep(Duration::from_millis(10));
            }
            drop(tx);
            worker.join().unwrap().unwrap();
            let snapshot = status.lock().unwrap();
            assert_eq!((snapshot.width, snapshot.height), (320, 180));
            assert!(snapshot.screen_decode_ms.is_some());
        }
    }
    #[test]
    fn slow_decoder_keeps_only_the_newest_complete_access_unit() {
        gst::init().unwrap();
        let input = input();
        for sequence in 0..600u32 { input.push_buffer(gst::Buffer::from_mut_slice(sequence.to_be_bytes().to_vec())).unwrap(); }
        assert_eq!(input.current_level_buffers(), 1);
        assert_eq!(input.current_level_bytes(), 4);
    }
    #[test]
    fn rejects_dependent_or_invalid_packets() {
        let mut bytes = crate::capture::packet(320, 180, 7, &[0, 0, 0, 1, 0x65]).unwrap();
        assert_eq!(packet(&bytes).unwrap().0, Format::Avc(320, 180));
        bytes[23] = 0; assert!(packet(&bytes).is_none());
        assert!(packet(&vec![0; MAX_PACKET + 1]).is_none());
        assert!(packet(&[]).is_none());
    }
}
