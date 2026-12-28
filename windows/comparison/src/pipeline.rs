use super::{buffer::Buffer, Control, Source, Status, Target};
use gst::{prelude::*, ClockTime, Element, MessageView, State};
use std::{
    collections::HashMap,
    sync::{mpsc, Arc},
    time::{Duration, Instant},
};

type Result<T> = std::result::Result<T, &'static str>;

#[cfg(windows)]
#[link(name = "gstd3d11-1.0")]
extern "C" {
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
    #[cfg(windows)]
    let shown = unsafe {
        let buffer = sample.buffer().ok_or(gst::FlowError::Error)?;
        let memory = gst::ffi::gst_buffer_peek_memory(buffer.as_mut_ptr(), 0);
        !memory.is_null()
            && gst_is_d3d11_memory(memory) != 0
            && (target.present)(
                target.context,
                gst_d3d11_memory_get_resource_handle(memory),
                gst_d3d11_memory_get_subresource_index(memory),
                width as u32,
                height as u32,
            )
    };
    #[cfg(not(windows))]
    let shown = (target.present)(
        target.context,
        std::ptr::null_mut(),
        0,
        width as u32,
        height as u32,
    );
    if !shown {
        return Err(gst::FlowError::Error);
    }
    let mut state = status.lock().unwrap();
    state.width = width;
    state.height = height;
    state.fps = fps;
    state.rendered += 1;
    Ok(gst::FlowSuccess::Ok)
}

fn video_sink(target: Arc<Target>, status: &Status) -> Result<gst::Bin> {
    let description = if cfg!(windows) {
        "d3d11upload ! d3d11convert ! video/x-raw(memory:D3D11Memory),format=BGRA ! appsink name=frames sync=true qos=true max-lateness=40000000 max-buffers=2"
    } else {
        "videoconvert ! appsink name=frames sync=true max-buffers=2"
    };
    let bin = gst::parse::bin_from_description(description, true).map_err(|_| "RENDERER")?;
    let sink = bin
        .by_name("frames")
        .unwrap()
        .downcast::<gst_app::AppSink>()
        .unwrap();
    let snapshot = status.clone();
    let render = move |sample| present(sample, &target, &snapshot);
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
                    if started { limits.reserve } else { high },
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

pub(super) fn run(
    source: Source,
    available: u64,
    rx: mpsc::Receiver<Control>,
    status: &Status,
    target: Arc<Target>,
) -> Result<()> {
    gst::init().map_err(|_| "RUNTIME")?;
    let (guard, volume) = build(&source, video_sink(target, status)?)?;
    let pipeline = &guard.0;
    let bus = pipeline.bus().ok_or("RUNTIME")?;
    let mut control = source.control;
    let policy = |rate| {
        Buffer::new(
            source.live,
            source.bitrate,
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
    pipeline.connect_deep_element_added(move |_, _, child| configure(child, &initial, false));
    let mut ready = pipeline.set_state(State::Paused).map_err(|_| "OPEN")?
        == gst::StateChangeSuccess::NoPreroll;
    let mut rate = 1.;
    let mut playing = false;
    let mut started = false;
    let mut adaptive = None::<Element>;
    let mut dropped = 0;
    let mut pending = HashMap::new();
    let mut last_progress = Instant::now();
    let mut last_position = 0;
    let mut finished = false;
    loop {
        match rx.recv_timeout(Duration::from_millis(30)) {
            Ok(next) => {
                control = Control {
                    seek: next.seek.or(control.seek),
                    ..next
                };
                if control.seek.is_some() {
                    finished = false;
                    last_progress = Instant::now();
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
                MessageView::Eos(_) => finished = true,
                MessageView::Qos(qos) => {
                    if message.src().is_some_and(|src| src.name() == "frames") {
                        dropped = dropped.max(qos.stats().1.value().max(0) as u64);
                    }
                }
                MessageView::AsyncDone(_) => ready = true,
                MessageView::Buffering(buffer) if !source.live => {
                    if let Some(element) =
                        message.src().and_then(|src| src.downcast_ref::<Element>())
                    {
                        if element.find_property("current-level-time-video").is_some() {
                            adaptive = Some(element.clone());
                        }
                    }
                    let key = message.src().map(|src| src.path_string());
                    if buffer.percent() < 100 {
                        pending.insert(key, buffer.percent());
                    } else {
                        pending.remove(&key);
                    }
                }
                _ => (),
            }
        }
        let ahead = adaptive.as_ref().map(|element| {
            let video = element.property::<u64>("current-level-time-video");
            let audio = element.property::<u64>("current-level-time-audio");
            (if audio == 0 { video } else { video.min(audio) }) / 1_000_000
        });
        let mut percent = pending.values().copied().min().unwrap_or(100);
        if percent < 100 {
            if let Some(ahead) = ahead {
                let needed = if !started {
                    limits.startup
                } else if playing {
                    250
                } else {
                    limits.resume
                };
                percent = (100 * ahead / needed).min(100) as i32;
            }
        }
        let play = ready && control.playing && percent == 100 && !finished;
        if ready && !source.live && (control.seek.is_some() || rate != control.rate) {
            let at = control
                .seek
                .take()
                .map(ClockTime::from_mseconds)
                .or_else(|| pipeline.query_position())
                .unwrap_or(ClockTime::ZERO);
            pipeline
                .seek(
                    control.rate,
                    gst::SeekFlags::FLUSH | gst::SeekFlags::ACCURATE,
                    gst::SeekType::Set,
                    at,
                    gst::SeekType::None,
                    ClockTime::NONE,
                )
                .map_err(|_| "SEEK")?;
            rate = control.rate;
            last_progress = Instant::now();
            pending.clear();
        }
        if play != playing {
            pipeline
                .set_state(if play { State::Playing } else { State::Paused })
                .map_err(|_| "STATE")?;
            playing = play;
        }
        if playing && (!started || limits != policy(rate)) {
            started = true;
            limits = policy(rate);
            for child in pipeline.iterate_recurse().into_iter().flatten() {
                configure(&child, &limits, true);
            }
        }
        if volume.property::<f64>("volume") != control.volume {
            volume.set_property("volume", control.volume);
        }
        let position = pipeline
            .query_position::<ClockTime>()
            .map(|value| value.mseconds())
            .unwrap_or(last_position);
        if position != last_position || (ready && !control.playing) || finished {
            last_progress = Instant::now();
        }
        if last_progress.elapsed() > Duration::from_secs(30) {
            return Err("TIMEOUT");
        }
        last_position = position;
        let duration = pipeline
            .query_duration::<ClockTime>()
            .map(|value| value.mseconds())
            .unwrap_or_default();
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
        let mut snapshot = status.lock().unwrap();
        snapshot.position = position;
        snapshot.duration = duration;
        snapshot.ready = ready;
        snapshot.playing = playing;
        snapshot.buffered = buffered;
        snapshot.dropped = dropped;
        snapshot.low = started
            && buffered > position
            && buffered - position < limits.low
            && duration > position + limits.low;
        snapshot.percent = if ready { percent } else { percent.min(99) };
        snapshot.ended = finished;
    }
}
