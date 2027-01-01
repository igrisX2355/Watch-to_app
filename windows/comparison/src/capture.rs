//! Desktop duplication and hardware-only AVC; no UI-thread pixel readback.
use gst::prelude::*;
use std::{sync::{Arc, atomic::{AtomicBool, AtomicU8, Ordering}}, thread, time::{Duration, SystemTime, UNIX_EPOCH}};
type Deliver = extern "C" fn(usize, *const u8, usize) -> bool;
pub struct Capture {
    stop: Arc<AtomicBool>,
    status: Arc<AtomicU8>,
    worker: Option<thread::JoinHandle<()>>,
}
#[no_mangle]
pub extern "C" fn comparison_capture_open(context: usize, deliver: Deliver) -> *mut Capture {
    let stop = Arc::new(AtomicBool::new(false));
    let status = Arc::new(AtomicU8::new(0));
    let (closed, state) = (stop.clone(), status.clone());
    let worker = thread::spawn(move || {
        let result = std::panic::catch_unwind(|| run(&closed, &state, context, deliver));
        if !matches!(result, Ok(Ok(()))) { state.store(2, Ordering::Release); }
    });
    Box::into_raw(Box::new(Capture { stop, status, worker: Some(worker) }))
}
#[no_mangle]
pub unsafe extern "C" fn comparison_capture_status(capture: &Capture) -> u8 {
    capture.status.load(Ordering::Acquire)
}
#[no_mangle]
pub unsafe extern "C" fn comparison_capture_close(capture: *mut Capture) {
    if capture.is_null() { return; }
    let mut capture = Box::from_raw(capture);
    capture.stop.store(true, Ordering::Release);
    if let Some(worker) = capture.worker.take() { let _ = worker.join(); }
}
fn run(stop: &AtomicBool, status: &AtomicU8, context: usize, deliver: Deliver) -> Result<(), ()> {
    gst::init().map_err(|_| ())?;
    let mut factories: Vec<_> = gst::ElementFactory::factories_with_type(
        gst::ElementFactoryType::VIDEO_ENCODER, gst::Rank::NONE).into_iter()
        .filter(|factory| factory.name().starts_with("mfh264") &&
            factory.metadata("klass").is_some_and(|value| value.contains("Hardware")))
        .collect();
    factories.sort_by_key(|factory| factory.name().to_string());
    for factory in factories {
        if stop.load(Ordering::Acquire) { return Ok(()); }
        let Ok(encoder) = factory.create().name("encoder").build() else { continue; };
        if encoder.find_property("gop-size").is_none() || !encoder.property::<bool>("d3d11-aware") { continue; }
        encoder.set_property("gop-size", 1i32);
        encoder.set_property("bitrate", 60_000u32);
        if encoder.find_property("bframes").is_some() { encoder.set_property("bframes", 0u32); }
        if encoder.find_property("low-latency").is_some() { encoder.set_property("low-latency", true); }
        let pipeline = gst::Pipeline::new();
        let input = gst::parse::bin_from_description(
            "d3d11screencapturesrc show-cursor=true ! video/x-raw(memory:D3D11Memory),framerate=60/1 ! d3d11convert ! video/x-raw(memory:D3D11Memory),format=NV12,width=[2,1920],height=[2,1080],pixel-aspect-ratio=1/1", true).map_err(|_| ())?;
        let output = gst::parse::bin_from_description(
            "h264parse config-interval=-1 ! video/x-h264,stream-format=byte-stream,alignment=au ! appsink name=frames sync=false max-buffers=1 drop=true", true).map_err(|_| ())?;
        let sink = output.by_name("frames").ok_or(())?.downcast::<gst_app::AppSink>().map_err(|_| ())?;
        pipeline.add_many([input.upcast_ref(), &encoder, output.upcast_ref()]).map_err(|_| ())?;
        gst::Element::link_many([input.upcast_ref(), &encoder, output.upcast_ref()]).map_err(|_| ())?;
        if pipeline.set_state(gst::State::Playing).is_err() { let _ = pipeline.set_state(gst::State::Null); continue; }
        let mut sequence = 0u32;
        let started = std::time::Instant::now();
        let mut delivered = false;
        while !stop.load(Ordering::Acquire) {
            if let Some(sample) = sink.try_pull_sample(gst::ClockTime::from_mseconds(40)) {
                let buffer = sample.buffer().ok_or(());
                let Ok(buffer) = buffer else { break; };
                // The receiver may drop any access unit. Never send dependent frames.
                if buffer.flags().contains(gst::BufferFlags::DELTA_UNIT) { break; }
                let Ok(data) = buffer.map_readable() else { break; };
                let Some(caps) = sample.caps().and_then(|caps| caps.structure(0)) else { break; };
                let (Ok(width), Ok(height)) = (caps.get::<i32>("width"), caps.get::<i32>("height")) else { break; };
                let Some(packet) = packet(width, height, sequence, data.as_slice()) else { break; };
                sequence = sequence.wrapping_add(1);
                delivered = true;
                status.store(1, Ordering::Release);
                if !deliver(context, packet.as_ptr(), packet.len()) { stop.store(true, Ordering::Release); }
            }
            if sink.is_eos() || (!delivered && started.elapsed() > Duration::from_secs(5)) { break; }
            if pipeline.bus().is_some_and(|bus| bus.pop_filtered(&[gst::MessageType::Error]).is_some()) { break; }
        }
        let _ = pipeline.set_state(gst::State::Null);
        if stop.load(Ordering::Acquire) { return Ok(()); }
        // Try another hardware device only before publishing the first frame.
        if delivered { return Err(()); }
    }
    Err(())
}
pub(super) fn packet(width: i32, height: i32, sequence: u32, data: &[u8]) -> Option<Vec<u8>> {
    if !(1..=4096).contains(&width) || !(1..=4096).contains(&height) || data.is_empty() || data.len() > 2_000_000-24 { return None; }
    let mut packet = Vec::with_capacity(24+data.len());
    packet.extend_from_slice(b"WTA1");
    packet.extend_from_slice(&(width as u16).to_be_bytes());
    packet.extend_from_slice(&(height as u16).to_be_bytes());
    let sent = SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_millis() as u64;
    packet.extend_from_slice(&sent.to_be_bytes());
    packet.extend_from_slice(&sequence.to_be_bytes());
    packet.extend_from_slice(&1u32.to_be_bytes());
    packet.extend_from_slice(data);
    Some(packet)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn independent_frame_header_is_network_order_and_bounded() {
        let bytes = packet(1920,1080,7,&[0,0,0,1,0x65]).unwrap();
        assert_eq!(&bytes[..8], &[87,84,65,49,7,128,4,56]);
        assert_eq!(&bytes[16..24], &[0,0,0,7,0,0,0,1]);
        assert_eq!(&bytes[24..], &[0,0,0,1,0x65]);
        assert!(packet(0,1080,0,&[1]).is_none());
        assert!(packet(1,1,0,&vec![0;2_000_000]).is_none());
    }
}
