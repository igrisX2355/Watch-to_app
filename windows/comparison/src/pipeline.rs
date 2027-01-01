use super::{buffer::Buffer, Control, Source, Status, Target};
use gst::{prelude::*, ClockTime, Element, MessageView, State};
use gst_video::{VideoFormat, VideoInfo, VideoMeta};
use std::{
    collections::HashMap,
    sync::{mpsc, Arc, Mutex},
    time::{Duration, Instant},
};

type Result<T> = std::result::Result<T, &'static str>;

fn with_rgba_frame<T>(sample: &gst::Sample, consume: impl FnOnce(&[u8], u32) -> T) -> Option<T> {
    let info = VideoInfo::from_caps(sample.caps()?).ok()?;
    if info.format() != VideoFormat::Rgba || info.width() == 0 || info.height() == 0 {
        return None;
    }
    let buffer = sample.buffer()?;
    let meta = buffer.meta::<VideoMeta>();
    let (offset, stride) = if let Some(meta) = meta {
        if meta.format() != info.format()
            || meta.width() != info.width()
            || meta.height() != info.height()
            || meta.n_planes() != 1
        {
            return None;
        }
        (meta.offset()[0], meta.stride()[0])
    } else {
        (info.offset()[0], info.stride()[0])
    };
    let stride = usize::try_from(stride).ok()?;
    let row = (info.width() as usize).checked_mul(4)?;
    if stride < row {
        return None;
    }
    let last_row = stride.checked_mul(info.height() as usize - 1)?;
    let end = offset.checked_add(last_row)?.checked_add(row)?;
    let bytes = buffer.map_readable().ok()?;
    Some(consume(bytes.get(offset..end)?, stride as u32))
}

#[cfg(windows)]
#[repr(C)]
struct D3dMemory {
    memory: gst::ffi::GstMemory,
    device: *mut std::ffi::c_void,
}

#[cfg(windows)]
#[link(name = "gstd3d11-1.0")]
extern "C" {
    fn gst_d3d11_device_new_for_adapter_luid(adapter: i64, flags: u32) -> *mut std::ffi::c_void;
    fn gst_d3d11_context_new(device: *mut std::ffi::c_void) -> *mut gst::ffi::GstContext;
    fn gst_d3d11_device_lock(device: *mut std::ffi::c_void);
    fn gst_d3d11_device_unlock(device: *mut std::ffi::c_void);
    fn gst_d3d11_memory_get_resource_handle(
        memory: *mut gst::ffi::GstMemory,
    ) -> *mut std::ffi::c_void;
    fn gst_d3d11_memory_get_subresource_index(memory: *mut gst::ffi::GstMemory) -> u32;
    fn gst_is_d3d11_memory(memory: *mut gst::ffi::GstMemory) -> i32;
}

fn present(
    sample: gst::Sample,
    target: &Target,
    status: &Status,
    software: bool,
    opened: Instant,
) -> std::result::Result<gst::FlowSuccess, gst::FlowError> {
    let caps = sample
        .caps()
        .and_then(|caps| caps.structure(0))
        .ok_or(gst::FlowError::NotNegotiated)?;
    let width = caps.get::<i32>("width").unwrap_or_default();
    let height = caps.get::<i32>("height").unwrap_or_default();
    let fps = caps
        .get::<gst::Fraction>("framerate")
        .map(|fps| fps.numer() as f64 / fps.denom() as f64)
        .unwrap_or_default();
    let shown = if software {
        with_rgba_frame(&sample, |bytes, stride| {
            (target.present)(
                target.context,
                bytes.as_ptr() as *mut _,
                stride,
                width as u32,
                height as u32,
            )
        })
        .unwrap_or(false)
    } else {
        #[cfg(windows)]
        unsafe {
            let buffer = sample.buffer().ok_or(gst::FlowError::Error)?;
            let memory = gst::ffi::gst_buffer_peek_memory(buffer.as_mut_ptr(), 0);
            if memory.is_null() || gst_is_d3d11_memory(memory) == 0 {
                false
            } else {
                let device = (*memory.cast::<D3dMemory>()).device;
                gst_d3d11_device_lock(device);
                let copied = (target.present)(
                    target.context,
                    gst_d3d11_memory_get_resource_handle(memory),
                    gst_d3d11_memory_get_subresource_index(memory),
                    width as u32,
                    height as u32,
                );
                gst_d3d11_device_unlock(device);
                copied
            }
        }
        #[cfg(not(windows))]
        {
            (target.present)(target.context, std::ptr::null_mut(), 0, width as u32, height as u32)
        }
    };
    if !shown {
        status.lock().unwrap().error = Some("RENDERER");
        return Err(gst::FlowError::Error);
    }
    let mut state = status.lock().unwrap();
    state.width = width;
    state.height = height;
    state.fps = fps;
    state.rendered += 1;
    state
        .first_frame_ms
        .get_or_insert(opened.elapsed().as_millis() as u64);
    Ok(gst::FlowSuccess::Ok)
}

fn skip_conversion(pad: &gst::Pad, buffer: &gst::BufferRef, last: Option<Instant>) -> bool {
    let Some(last) = last else { return false };
    let Some(pts) = buffer.pts() else {
        return false;
    };
    let Some(element) = pad.parent_element() else {
        return false;
    };
    if element.current_state() != State::Playing {
        return false;
    }
    let Some(now) = element.current_running_time() else {
        return false;
    };
    let Some(segment) = pad.sticky_event::<gst::event::Segment>(0) else {
        return false;
    };
    let Some(segment) = segment.segment().downcast_ref::<ClockTime>() else {
        return false;
    };
    let end = pts.saturating_add(buffer.duration().unwrap_or(ClockTime::from_mseconds(40)));
    segment.to_running_time(end).is_some_and(|deadline| {
        let late = now.saturating_sub(deadline).mseconds();
        late > 0 && last.elapsed() < Duration::from_millis(late.clamp(80, 250))
    })
}

fn video_sink(
    target: Arc<Target>,
    status: &Status,
    software: bool,
    opened: Instant,
) -> Result<gst::Bin> {
    let description = if software {
        "queue max-size-buffers=1 max-size-time=0 max-size-bytes=0 ! videoconvert name=rgba qos=false ! video/x-raw,format=RGBA ! appsink name=frames sync=true qos=false max-buffers=2"
    } else if cfg!(windows) {
        "d3d11upload ! d3d11convert ! video/x-raw(memory:D3D11Memory),format=BGRA ! appsink name=frames sync=true qos=true max-lateness=40000000 max-buffers=2"
    } else {
        "videoconvert ! appsink name=frames sync=true max-buffers=2"
    };
    let bin = gst::parse::bin_from_description(description, true).map_err(|_| "RENDERER")?;
    if software {
        let cores = std::thread::available_parallelism().map_or(1, usize::from);
        let converter = bin.by_name("rgba").ok_or("RENDERER")?;
        converter.set_property("n-threads", cores.div_ceil(2).min(4) as u32);
        let last = Mutex::new(None);
        let counts = status.clone();
        converter.static_pad("sink").ok_or("RENDERER")?.add_probe(
            gst::PadProbeType::BUFFER | gst::PadProbeType::EVENT_DOWNSTREAM,
            move |pad, info| {
                let mut previous = last.lock().unwrap();
                if let Some(buffer) = info.buffer() {
                    if skip_conversion(pad, buffer, *previous) {
                        counts.lock().unwrap().dropped += 1;
                        return gst::PadProbeReturn::Drop;
                    }
                    *previous = Some(Instant::now());
                } else if info
                    .event()
                    .is_some_and(|event| event.type_() == gst::EventType::Segment)
                {
                    *previous = None;
                }
                gst::PadProbeReturn::Ok
            },
        );
    }
    let sink = bin
        .by_name("frames")
        .unwrap()
        .downcast::<gst_app::AppSink>()
        .unwrap();
    let snapshot = status.clone();
    let render = move |sample| present(sample, &target, &snapshot, software, opened);
    let preroll = render.clone();
    sink.set_callbacks(
        gst_app::AppSinkCallbacks::builder()
            .new_preroll(move |sink| preroll(sink.pull_preroll().map_err(|_| gst::FlowError::Eos)?))
            .new_sample(move |sink| render(sink.pull_sample().map_err(|_| gst::FlowError::Eos)?))
            .build(),
    );
    Ok(bin)
}

fn configure(element: &Element, limits: &Buffer, started: bool) {
    let name = element
        .factory()
        .map(|factory| factory.name().to_string())
        .unwrap_or_default();
    let high = if started {
        limits.resume
    } else {
        limits.startup
    };
    match name.as_str() {
        "queue2" => {
            element.set_property("low-watermark", 0.01_f64);
            element.set_property(
                "high-watermark",
                (high as f64 / limits.forward as f64).max(0.02),
            );
        }
        "dashdemux2" | "hlsdemux2" => {
            element.set_property("high-watermark-fragments", 0_f64);
            element.set_property("low-watermark-fragments", 0_f64);
            for (key, value) in [
                ("max-buffering-time", limits.forward),
                ("high-watermark-time", limits.forward),
                (
                    "low-watermark-time",
                    if started {
                        limits.reserve.min(limits.forward * 3 / 4)
                    } else {
                        high.min(limits.forward * 3 / 4)
                    },
                ),
            ] {
                if element
                    .find_property(key)
                    .is_some_and(|property| property.value_type() == u64::static_type())
                {
                    element.set_property(key, value * 1_000_000);
                }
            }
        }
        "playbin3" | "uridecodebin3" | "urisourcebin" => {
            element.set_property("buffer-duration", (limits.forward * 1_000_000) as i64);
            element.set_property("buffer-size", limits.bytes);
        }
        _ => (),
    }
}

struct Pipeline(gst::Pipeline);
impl Drop for Pipeline {
    fn drop(&mut self) {
        let _ = self.0.set_state(State::Null);
    }
}

fn build(source: &Source, sink: gst::Bin) -> Result<(Pipeline, Element)> {
    let make = |name: &str| {
        gst::ElementFactory::make(name)
            .build()
            .map_err(|_| "PLUGIN")
    };
    if let Some(audio) = &source.audio {
        let pipeline = gst::Pipeline::new();
        let volume = make("volume")?;
        let audio_sink = make(if cfg!(test) {
            "fakesink"
        } else {
            "autoaudiosink"
        })?;
        let convert = make("audioconvert")?;
        let resample = make("audioresample")?;
        let chain = [&convert, &resample, &volume, &audio_sink];
        pipeline.add_many(chain).map_err(|_| "AUDIO")?;
        Element::link_many(chain).map_err(|_| "AUDIO")?;
        pipeline.add(&sink).map_err(|_| "RENDERER")?;
        for (uri, prefix, dest) in [
            (&source.uri, "video_", sink.upcast::<Element>()),
            (audio, "audio_", convert),
        ] {
            let decoder = make("uridecodebin3")?;
            decoder.set_property("uri", uri);
            decoder.set_property("use-buffering", true);
            let input = dest.static_pad("sink").ok_or("PAD")?;
            decoder.connect_pad_added(move |_, pad| {
                if pad.name().starts_with(prefix) && !input.is_linked() {
                    let _ = pad.link(&input);
                }
            });
            pipeline.add(&decoder).map_err(|_| "DECODER")?;
        }
        Ok((Pipeline(pipeline), volume))
    } else {
        let player = make("playbin3")?;
        player.set_property("video-sink", &sink);
        if cfg!(test) {
            player.set_property("audio-sink", make("fakesink")?);
        }
        player.set_property("uri", &source.uri);
        Ok((
            Pipeline(player.clone().downcast().map_err(|_| "RUNTIME")?),
            player,
        ))
    }
}

#[cfg(any(windows, test))]
pub(super) fn supports_rendition(caps: &gst::CapsRef, variant: &super::Rendition) -> bool {
    let Some((codec, mut request)) = variant.codec.split(',').map(str::trim).find_map(|codec| {
        let caps = gst_pbutils::codec_utils_caps_from_mime_codec(codec)?;
        caps.structure(0)?.name().starts_with("video/").then_some((codec, caps))
    }) else {
        return false;
    };
    let request_mut = request.make_mut();
    for structure in request_mut.iter_mut() {
        if let Some(profile) = codec.strip_prefix("vp09.").and_then(|details| details.split('.').next()) {
            let Ok(profile @ 0..=3) = profile.parse::<u8>() else { return false };
            structure.set("profile", profile.to_string());
        }
        if variant.width > 0 && variant.height > 0 {
            structure.set("width", variant.width as i32);
            structure.set("height", variant.height as i32);
        }
        if variant.fps.is_finite() && variant.fps > 0. && variant.fps <= 240. {
            let fraction = gst::Fraction::approximate_f64(variant.fps);
            if let Some(fraction) = fraction {
                structure.set("framerate", fraction);
            }
        }
    }
    caps.can_intersect(&request)
}

#[cfg(test)]
mod frame_tests {
    use super::*;

    #[test]
    fn manual_profile_requires_matching_dimensions_rate_and_decoder() {
        gst::init().unwrap();
        let mut source: Source = serde_json::from_value(serde_json::json!({
            "uri":"primary", "live":false, "mode":"auto", "bitrate":33000000,
            "control":{"playing":true,"rate":1,"volume":1},
            "ladder":[{"width":3840,"height":2160,"fps":59.94,"bitrate":33000000,"codec":"vp09.02.51.10"}],
            "alternatives":[
                {"uri":"smaller","rendition":{"width":2560,"height":1440,"fps":59.94,"bitrate":12000000,"codec":"vp09.00.51.08"}},
                {"uri":"slower","rendition":{"width":3840,"height":2160,"fps":30,"bitrate":13000000,"codec":"vp09.00.51.08"}},
                {"uri":"equivalent","rendition":{"width":3840,"height":2160,"fps":59.94,"bitrate":28000000,"codec":"vp09.00.51.08"}}
            ]
        })).unwrap();
        let profile_zero: gst::Caps = "video/x-vp9,profile=(string)0".parse().unwrap();
        select_profile(&mut source, |_| true);
        assert_eq!(source.uri, "primary");
        select_profile(&mut source, |_| false);
        assert_eq!(source.uri, "primary");
        source.mode = "software".into();
        select_profile(&mut source, |variant| supports_rendition(&profile_zero, variant));
        assert_eq!(source.uri, "primary");
        source.mode = "auto".into();
        select_profile(&mut source, |variant| supports_rendition(&profile_zero, variant));
        assert_eq!(source.uri, "equivalent");
        assert_eq!(source.bitrate, 28_000_000);
    }

    #[test]
    fn stalled_buffer_must_reach_a_new_high_and_cannot_wait_forever() {
        let start = Instant::now();
        let at = |seconds| start + Duration::from_secs(seconds);
        let mut watch = StallWatch::new(start);
        assert!(!watch.stalled(at(5), 1000));
        assert!(!watch.stalled(at(16), 700));
        assert!(watch.stalled(at(20), 1000));
        let mut slow = StallWatch::new(start);
        assert!(!slow.stalled(at(12), 100));
        assert!(!slow.stalled(at(24), 200));
        assert!(slow.stalled(at(28), 300));
        assert!(StallWatch::new(start).stalled(at(15), 0));
    }

    #[test]
    fn maps_offset_and_padded_rgba_rows() {
        gst::init().unwrap();
        let caps = VideoInfo::builder(VideoFormat::Rgba, 2, 2).build().unwrap().to_caps().unwrap();
        for (stride, offset, size, valid) in [(16, 4, 36, true), (-16, 20, 36, false), (16, 4, 27, false)] {
            let mut buffer = gst::Buffer::from_mut_slice((0..size as u8).collect::<Vec<_>>());
            VideoMeta::add_full(buffer.get_mut().unwrap(), gst_video::VideoFrameFlags::empty(), VideoFormat::Rgba, 2, 2, &[offset], &[stride]).unwrap();
            let sample = gst::Sample::builder().caps(&caps).buffer(&buffer).build();
            let result = with_rgba_frame(&sample, |bytes, stride| {
                assert_eq!(stride, 16);
                assert_eq!(&bytes[..8], &[4, 5, 6, 7, 8, 9, 10, 11]);
                assert_eq!(&bytes[16..24], &[20, 21, 22, 23, 24, 25, 26, 27]);
            });
            assert_eq!(result.is_some(), valid);
        }
    }
}

#[cfg(windows)]
fn decoder_policy(source: &mut Source, adapter: i64) -> Vec<u32> {
    let mut hardware = Vec::new();
    let decoders = gst::ElementFactory::factories_with_type(
        gst::ElementFactoryType::DECODER | gst::ElementFactoryType::MEDIA_VIDEO,
        gst::Rank::NONE,
    );
    for factory in decoders {
        let name = factory.name();
        if !name.starts_with("d3d11") || !name.ends_with("dec") {
            continue;
        }
        let matches_adapter = source.mode != "software"
            && adapter != 0
            && factory.create().build().ok().is_some_and(|decoder| {
                decoder.find_property("adapter-luid").is_some()
                    && decoder.property::<i64>("adapter-luid") == adapter
            });
        factory.set_rank(if matches_adapter {
            gst::Rank::PRIMARY + 100
        } else {
            gst::Rank::NONE
        });
        if matches_adapter {
            hardware.extend(factory.static_pad_templates().iter().filter_map(|pad| {
                (pad.direction() == gst::PadDirection::Sink).then(|| pad.caps())
            }));
        }
    }
    let supported = |variant: &super::Rendition| hardware.iter().any(|caps| supports_rendition(caps, variant));
    select_profile(source, supported);
    safe_ladder(source, supported)
}

#[cfg(any(windows, test))]
fn select_profile(source: &mut Source, supported: impl Fn(&super::Rendition) -> bool) {
    let [primary] = source.ladder.as_slice() else { return };
    if source.mode == "software" || source.live || source.alternatives.is_empty() || supported(primary) {
        return;
    }
    if let Some(index) = source.alternatives.iter().position(|route| {
        let candidate = &route.rendition;
        candidate.width == primary.width && candidate.height == primary.height
            && candidate.fps == primary.fps && supported(candidate)
    }) {
        let route = source.alternatives.swap_remove(index);
        source.uri = route.uri;
        source.bitrate = u64::from(route.rendition.bitrate);
        source.ladder[0] = route.rendition;
    }
}

pub(super) fn safe_ladder(
    source: &Source,
    supported: impl Fn(&super::Rendition) -> bool,
) -> Vec<u32> {
    let blocked = source
        .ladder
        .iter()
        .filter(|variant| variant.height > 720 && u64::from(variant.bitrate) > source.bitrate)
        .filter(|variant| !supported(variant))
        .map(|variant| variant.bitrate)
        .min();
    let mut ladder: Vec<_> = source
        .ladder
        .iter()
        .filter(|variant| blocked.is_none_or(|limit| variant.bitrate < limit))
        .map(|variant| variant.bitrate)
        .collect();
    ladder.sort_unstable();
    ladder.dedup();
    ladder
}

struct StallWatch {
    since: Instant,
    progress: Instant,
    high_water: u64,
}

impl StallWatch {
    fn new(now: Instant) -> Self {
        Self {
            since: now,
            progress: now,
            high_water: 0,
        }
    }

    fn stalled(&mut self, now: Instant, ahead: u64) -> bool {
        if ahead > self.high_water {
            self.high_water = ahead;
            self.progress = now;
        }
        now.duration_since(self.since) >= Duration::from_secs(28)
            || now.duration_since(self.progress) >= Duration::from_secs(15)
    }
}

fn observed_level(element: &Element, audio_expected: bool) -> u64 {
    let video = element.property::<u64>("current-level-time-video");
    let audio = element.property::<u64>("current-level-time-audio");
    (if audio == 0 && !audio_expected {
        video
    } else {
        video.min(audio)
    }) / 1_000_000
}

pub(super) fn run(
    source: Source,
    available: u64,
    rx: mpsc::Receiver<Control>,
    status: &Status,
    target: Arc<Target>,
) -> Result<()> {
    let opened = Instant::now();
    gst::init().map_err(|_| "RUNTIME")?;
    if source.screen { return run_screen(source, rx, status, target); }
    let software = source.mode == "software";
    let adapter = target.adapter;
    #[cfg(windows)]
    let mut source = source;
    #[cfg(windows)]
    let ladder = decoder_policy(&mut source, adapter);
    #[cfg(not(windows))]
    let ladder = safe_ladder(&source, |_| false);
    let (guard, volume) = build(&source, video_sink(target, status, software, opened)?)?;
    let pipeline = &guard.0;
    #[cfg(windows)]
    if !software && adapter != 0 {
        unsafe {
            const D3D11_CREATE_DEVICE_BGRA_SUPPORT: u32 = 0x20;
            let device = gst_d3d11_device_new_for_adapter_luid(adapter, D3D11_CREATE_DEVICE_BGRA_SUPPORT);
            if device.is_null() {
                return Err("RENDERER");
            }
            let context = gst_d3d11_context_new(device);
            gst::ffi::gst_object_unref(device.cast());
            if context.is_null() {
                return Err("RENDERER");
            }
            let context: gst::Context = gst::glib::translate::from_glib_full(context);
            pipeline.set_context(&context);
        }
    }
    #[cfg(not(windows))]
    let _ = adapter;
    let bus = pipeline.bus().ok_or("RUNTIME")?;
    let mut control = source.control;
    let policy = |rate| {
        Buffer::new(
            source.live,
            ladder
                .last()
                .map_or(source.bitrate, |&bitrate| u64::from(bitrate)),
            rate,
            available / if source.audio.is_some() { 2 } else { 1 },
        )
    };
    let mut limits = policy(control.rate);
    let initial = policy(control.rate);
    configure(pipeline.upcast_ref(), &initial, false);
    for child in pipeline.children() {
        configure(&child, &initial, false);
    }
    let adaptive = Arc::new(Mutex::new(None::<Element>));
    let detected = adaptive.clone();
    let stats = status.clone();
    let initial_bitrate = if source.ladder.len() > 1 {
        source.bitrate as u32
    } else {
        0
    };
    pipeline.connect_deep_element_added(move |_, _, child| {
        configure(child, &initial, false);
        if let Some(factory) = child.factory() {
            if factory.klass().contains("Decoder/Video")
                || factory.klass().contains("Video/Decoder")
            {
                stats.lock().unwrap().decoder = factory.name().to_string();
            }
            if matches!(factory.name().as_str(), "hlsdemux2" | "dashdemux2") {
                if initial_bitrate > 0 {
                    if child.find_property("start-bitrate").is_some() {
                        child.set_property("start-bitrate", initial_bitrate);
                    }
                    child.set_property("max-bitrate", initial_bitrate);
                }
                *detected.lock().unwrap() = Some(child.clone());
            }
        }
    });
    let mut ready =
        pipeline.set_state(State::Paused).map_err(|_| "OPEN")? != gst::StateChangeSuccess::Async;
    let mut rate = 1.;
    let mut playing = false;
    let mut started = false;
    let mut has_audio = false;
    let mut bitrate_cap = initial_bitrate;
    let mut last_evaluation = Instant::now();
    let mut last_frames = (0u64, 0u64);
    let mut duration = 0;
    let mut seek_start = None::<Instant>;
    let mut verify_position = None::<u64>;
    let mut last_base_rate = 1.;
    let mut instant_rates = true;
    let mut dropped = 0;
    let mut pending = HashMap::new();
    let mut watch = StallWatch::new(Instant::now());
    let mut last_position = 0;
    let mut finished = false;
    loop {
        let interval = if !ready || seek_start.is_some() {
            25
        } else if !control.playing || finished {
            450
        } else {
            100
        };
        match rx.recv_timeout(Duration::from_millis(interval)) {
            Ok(next) => {
                for next in std::iter::once(next).chain(rx.try_iter()) {
                    control = Control {
                        seek: next.seek.or(control.seek),
                        ..next
                    };
                }
                if control.seek.is_some() {
                    finished = false;
                    verify_position = None;
                    watch = StallWatch::new(Instant::now());
                }
            }
            Err(mpsc::RecvTimeoutError::Disconnected) => return Ok(()),
            Err(_) => (),
        }
        for message in bus.iter() {
            match message.view() {
                MessageView::Error(error) => {
                    return Err(
                        if error.error().matches(gst::ResourceError::NotAuthorized) {
                            "DENIED"
                        } else if error.error().is::<gst::ResourceError>() {
                            "TRANSPORT"
                        } else {
                            "DECODER"
                        },
                    )
                }
                MessageView::Eos(_) if control.seek.is_none() => {
                    finished = true;
                    ready = true;
                    verify_position = None;
                }
                MessageView::DurationChanged(_) => duration = 0,
                MessageView::Qos(qos) => {
                    if message.src().is_some_and(|src| src.name() == "frames") {
                        dropped = dropped.max(qos.stats().1.value().max(0) as u64);
                    }
                }
                MessageView::AsyncDone(_) if message.src() == Some(pipeline.upcast_ref()) => {
                    ready = true
                }
                MessageView::Buffering(buffer) if !source.live => {
                    let Some(key) = message.src().cloned() else {
                        continue;
                    };
                    if buffer.percent() < 100 {
                        pending.insert(key, buffer.percent());
                    } else {
                        pending.remove(&key);
                    }
                }
                _ => (),
            }
        }
        if !ready
            && pipeline
                .state(ClockTime::ZERO)
                .0
                .is_ok_and(|state| state != gst::StateChangeSuccess::Async)
        {
            ready = true;
        }
        if ready && duration == 0 {
            duration = pipeline
                .query_duration::<ClockTime>()
                .map(|time| time.mseconds())
                .unwrap_or(0);
        }
        let position = pipeline
            .query_position::<ClockTime>()
            .map(|time| time.mseconds())
            .unwrap_or(last_position);
        let base_rate = control.base_rate.unwrap_or(control.rate);
        if ready && !source.live {
            let refine = verify_position
                .take()
                .filter(|at| at.abs_diff(position) > 450);
            let requested = control.seek.take();
            if requested.is_some() || refine.is_some() || last_base_rate != base_rate {
                let at = requested.or(refine).unwrap_or(position);
                let mut seekable = gst::query::Seeking::new(gst::Format::Time);
                if pipeline.query(&mut seekable) && !seekable.result().0 {
                    return Err("SEEK");
                }
                let adaptive_seek = requested.is_some() && adaptive.lock().unwrap().is_some();
                let fast = !adaptive_seek && requested.is_some() && position.abs_diff(at) > 5000;
                let flags = if fast {
                    verify_position = Some(at);
                    gst::SeekFlags::KEY_UNIT | gst::SeekFlags::SNAP_BEFORE
                } else if adaptive_seek || refine.is_some() {
                    gst::SeekFlags::ACCURATE
                } else {
                    gst::SeekFlags::empty()
                };
                let result = pipeline.seek(
                    base_rate,
                    gst::SeekFlags::FLUSH | flags,
                    gst::SeekType::Set,
                    ClockTime::from_mseconds(at),
                    gst::SeekType::None,
                    ClockTime::NONE,
                );
                if result.is_err() && (fast || adaptive_seek) {
                    verify_position = None;
                    pipeline
                        .seek(
                            base_rate,
                            gst::SeekFlags::FLUSH,
                            gst::SeekType::Set,
                            ClockTime::from_mseconds(at),
                            gst::SeekType::None,
                            ClockTime::NONE,
                        )
                        .map_err(|_| "SEEK")?;
                } else {
                    result.map_err(|_| "SEEK")?;
                }
                last_base_rate = base_rate;
                rate = base_rate;
                ready = false;
                finished = false;
                watch = StallWatch::new(Instant::now());
                seek_start.get_or_insert(watch.since);
                pending.clear();
                let mut snapshot = status.lock().unwrap();
                snapshot.ready = false;
                snapshot.phase = "Seeking";
                snapshot.buffered = at;
                snapshot.percent = 0;
                continue;
            }
            if let Some(start) = seek_start.take() {
                status.lock().unwrap().seek_ms = start.elapsed().as_millis() as u64;
            }
            if instant_rates && playing && rate != control.rate {
                let instant = pipeline.seek(
                    control.rate,
                    gst::SeekFlags::INSTANT_RATE_CHANGE,
                    gst::SeekType::None,
                    ClockTime::NONE,
                    gst::SeekType::None,
                    ClockTime::NONE,
                );
                if instant.is_ok() {
                    rate = control.rate;
                } else {
                    instant_rates = false;
                }
            }
        }
        let demux = adaptive
            .lock()
            .unwrap()
            .clone()
            .filter(|element| element.has_as_ancestor(pipeline));
        let mut bandwidth = 0;
        let ahead = demux.as_ref().map(|element| {
            has_audio |= element.property::<u64>("current-level-time-audio") > 0;
            bandwidth = element.property::<u32>("current-bandwidth");
            observed_level(element, has_audio)
        });
        pending.retain(|element, _| {
            element == pipeline.upcast_ref::<gst::Object>() || element.has_as_ancestor(pipeline)
        });
        let mut percent = pending.values().copied().min().unwrap_or(100);
        if percent < 100 {
            if let Some(level) = ahead {
                percent = limits.progress(
                    level,
                    (duration > 0).then(|| duration.saturating_sub(position)),
                    started,
                    playing,
                );
            }
        }
        let play = ready && control.playing && percent == 100 && !finished;
        if ready && play != playing {
            pipeline
                .set_state(if play { State::Playing } else { State::Paused })
                .map_err(|_| "STATE")?;
            playing = play;
        }
        if playing && (!started || limits != policy(base_rate)) {
            started = true;
            limits = policy(base_rate);
            for child in pipeline.iterate_recurse().into_iter().flatten() {
                configure(&child, &limits, true);
            }
        }
        if volume.property::<f64>("volume") != control.volume {
            volume.set_property("volume", control.volume);
        }
        let mut query = gst::query::Buffering::new(gst::Format::Time);
        let buffered = if let Some(ahead) = ahead {
            position.saturating_add(ahead)
        } else if pipeline.query(&mut query) {
            match query.range().1 {
                gst::GenericFormattedValue::Time(Some(end)) => end.mseconds(),
                _ => position,
            }
        } else {
            position
        };
        let now = Instant::now();
        if position != last_position || (ready && !control.playing) || finished {
            watch = StallWatch::new(now);
        } else if watch.stalled(now, buffered.saturating_sub(position)) {
            return Err("TIMEOUT");
        }
        last_position = position;
        if initial_bitrate > 0
            && started
            && control.playing
            && last_evaluation.elapsed() >= Duration::from_secs(6)
        {
            if let (Some(element), Some(level)) = (demux.as_ref(), ahead) {
                let rendered = {
                    let snapshot = status.lock().unwrap();
                    dropped = dropped.max(snapshot.dropped);
                    snapshot.rendered
                };
                let lost = dropped.saturating_sub(last_frames.1);
                let frames = rendered.saturating_sub(last_frames.0);
                let overloaded = lost > 2 && lost * 25 > frames;
                let next = if overloaded || level < limits.low || !playing {
                    ladder.iter().rev().find(|&&bits| bits < bitrate_cap)
                } else if frames > 0 && level >= limits.low * 2 {
                    ladder.iter().find(|&&bits| {
                        bits > bitrate_cap && (bits as f64 * base_rate * 1.4) < bandwidth as f64
                    })
                } else {
                    None
                };
                if let Some(bits) = next {
                    bitrate_cap = *bits;
                    element.set_property("max-bitrate", bitrate_cap);
                }
                last_frames = (rendered, dropped);
                last_evaluation = Instant::now();
            }
        }
        let mut snapshot = status.lock().unwrap();
        snapshot.position = position;
        snapshot.bandwidth = bandwidth;
        snapshot.phase = if finished {
            "Ended"
        } else if seek_start.is_some() {
            "Seeking"
        } else if !ready {
            "Preroll"
        } else if !control.playing {
            "Paused"
        } else if playing {
            "Playing"
        } else if started {
            "Rebuffering"
        } else {
            "Preparing"
        };
        if ready {
            snapshot.revision = control.revision;
        }
        snapshot.duration = duration;
        snapshot.ready = ready;
        snapshot.playing = playing;
        snapshot.buffered = buffered;
        snapshot.dropped = snapshot.dropped.max(dropped);
        snapshot.low = started
            && buffered > position
            && buffered - position < limits.low
            && duration > position + limits.low;
        snapshot.percent = if ready { percent } else { percent.min(99) };
        snapshot.ended = finished;
    }
}

// Screen frames are already at the live edge. Keep this path independent of
// the multi-second startup/resume policy required by on-demand playback.
fn run_screen(source: Source, rx: mpsc::Receiver<Control>, status: &Status, target: Arc<Target>) -> Result<()> {
    if !source.uri.starts_with("http://127.0.0.1:") { return Err("DENIED"); }
    let opened = Instant::now();
    let adapter = target.adapter;
    let sink = video_sink(target, status, false, opened)?;
    let frames = sink.by_name("frames").ok_or("RENDERER")?;
    frames.set_property("sync", false);
    frames.set_property("max-buffers", 1u32);
    frames.set_property("drop", true);
    let input = gst::ElementFactory::make("souphttpsrc")
        .property("location", &source.uri).property("do-timestamp", true)
        .build().map_err(|_| "PLUGIN")?;
    let parser = gst::ElementFactory::make("h264parse").build().map_err(|_| "PLUGIN")?;
    let decoder = gst::ElementFactory::make("decodebin3").build().map_err(|_| "PLUGIN")?;
    let guard = Pipeline(gst::Pipeline::new());
    let pipeline = &guard.0;
    pipeline.add_many([&input, &parser, &decoder, sink.upcast_ref()]).map_err(|_| "OPEN")?;
    Element::link_many([&input, &parser, &decoder]).map_err(|_| "OPEN")?;
    decoder.connect_pad_added(move |_, pad| {
        if let Some(dest) = sink.static_pad("sink") { if !dest.is_linked() { let _ = pad.link(&dest); } }
    });
    #[cfg(windows)]
    if adapter != 0 {
        unsafe {
            let device = gst_d3d11_device_new_for_adapter_luid(adapter, 0x20);
            if device.is_null() { return Err("RENDERER"); }
            let context = gst_d3d11_context_new(device);
            gst::ffi::gst_object_unref(device.cast());
            if context.is_null() { return Err("RENDERER"); }
            let context: gst::Context = gst::glib::translate::from_glib_full(context);
            pipeline.set_context(&context);
        }
    }
    #[cfg(not(windows))]
    let _ = adapter;
    let stats = status.clone();
    pipeline.connect_deep_element_added(move |_, _, child| {
        if let Some(factory) = child.factory() {
            if factory.klass().contains("Decoder/Video") || factory.klass().contains("Video/Decoder") {
                stats.lock().unwrap().decoder = factory.name().to_string();
            }
        }
        if child.find_property("low-latency").is_some() { child.set_property("low-latency", true); }
    });
    let bus = pipeline.bus().ok_or("RUNTIME")?;
    pipeline.set_state(State::Playing).map_err(|_| "OPEN")?;
    loop {
        match rx.recv_timeout(Duration::from_millis(25)) {
            Ok(control) => { pipeline.set_state(if control.playing { State::Playing } else { State::Paused }).map_err(|_| "OPEN")?; }
            Err(mpsc::RecvTimeoutError::Disconnected) => return Ok(()),
            Err(_) => {}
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
        state.playing = state.ready;
    }
}
