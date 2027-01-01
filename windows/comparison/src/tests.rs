use super::*;
use std::time::{Duration, Instant};

extern "C" fn show(_: usize, _: *mut std::ffi::c_void, _: u32, width: u32, height: u32) -> bool {
    width > 0 && height > 0
}

extern "C" fn release(_: usize) {}

#[test]
fn invalid_source_cannot_create_a_session() {
    let result = unsafe { comparison_open(c"{}".as_ptr(), 0, 0, 0, show, release) };
    assert!(result.is_null());
}

#[test]
fn canceled_queued_player_releases_without_waiting_for_the_active_decoder() {
    extern "C" fn released(context: usize) {
        let signal = unsafe { Arc::from_raw(context as *const AtomicBool) };
        signal.store(true, Ordering::Release);
    }
    let _active = ACTIVE.lock().unwrap();
    let signal = Arc::new(AtomicBool::new(false));
    let context = Arc::into_raw(signal.clone()) as usize;
    let source = c"{\"uri\":\"file:///unused\",\"live\":false,\"bitrate\":0,\"control\":{\"rate\":1,\"playing\":true,\"volume\":0}}";
    let session = unsafe { comparison_open(source.as_ptr(), 0, 0, context, show, released) };
    assert!(!session.is_null());
    unsafe { comparison_close(session); }
    let start = Instant::now();
    while !signal.load(Ordering::Acquire) && start.elapsed() < Duration::from_secs(1) {
        std::thread::sleep(Duration::from_millis(5));
    }
    assert!(signal.load(Ordering::Acquire), "retired player still holds its texture behind the active player");
}

#[test]
fn auto_caps_before_the_first_unsupported_codec_even_if_later_rates_are_safe() {
    gst::init().unwrap();
    let source: Source = serde_json::from_value(serde_json::json!({
        "uri": "file:///fixture", "live": false, "bitrate": 2000000,
        "control": {"rate": 1.0, "playing": true, "volume": 0.5},
        "ladder": [
            {"height": 720, "bitrate": 2000000, "codec": "avc1.4d401f"},
            {"height": 1080, "bitrate": 3000000, "codec": "av01.0.05M.08"},
            {"height": 1080, "bitrate": 4000000, "codec": "avc1.640028"}
        ]
    }))
    .unwrap();
    let h264: gst::Caps = "video/x-h264".parse().unwrap();
    let av1: gst::Caps = "video/x-av1".parse().unwrap();
    assert_eq!(pipeline::safe_ladder(&source, |variant| pipeline::supports_rendition(&h264, variant)), [2_000_000]);
    assert_eq!(
        pipeline::safe_ladder(&source, |variant| pipeline::supports_rendition(&h264, variant) || pipeline::supports_rendition(&av1, variant)),
        [2_000_000, 3_000_000, 4_000_000]
    );
}

#[test]
fn auto_checks_profile_dimensions_and_frame_rate() {
    gst::init().unwrap();
    let caps: gst::Caps = "video/x-vp9,profile=(string)0,width=(int)[1,2560],height=(int)[1,1440],framerate=(fraction)[0/1,60/1]".parse().unwrap();
    let mut variant = Rendition { bitrate: 10_000_000, width: 2560, height: 1440, fps: 60., codec: "vp09.00.51.08,mp4a.40.2".into() };
    assert!(pipeline::supports_rendition(&caps, &variant));
    variant.fps = 120.;
    assert!(!pipeline::supports_rendition(&caps, &variant));
    variant.fps = 60.;
    variant.width = 3840;
    variant.height = 2160;
    assert!(!pipeline::supports_rendition(&caps, &variant));
    variant.width = 2560;
    variant.height = 1440;
    variant.codec = "vp09.02.51.10,mp4a.40.2".into();
    assert!(!pipeline::supports_rendition(&caps, &variant));
}

#[test]
fn required_plugins_load() {
    gst::init().unwrap();
    for name in [
        "playbin3",
        "uridecodebin3",
        "appsink",
        "queue2",
        "audioconvert",
        "volume",
    ] {
        assert!(gst::ElementFactory::find(name).is_some(), "Missing {name}");
    }
    if cfg!(windows) {
        for name in ["hlsdemux2", "dashdemux2", "autoaudiosink", "souphttpsrc"] {
            assert!(gst::ElementFactory::find(name).is_some(), "Missing {name}");
        }
    }
}

#[test]
#[cfg(not(windows))]
fn decodes_real_2160p60_with_separate_audio() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../test/fixtures")
        .canonicalize()
        .unwrap();
    let control = Control {
        playing: true,
        rate: 1.,
        volume: 0.,
        seek: None,
        revision: 0,
        base_rate: None,
    };
    let source = Source {
            screen: false,
            screen_session: 0,
        uri: format!("file://{}/blank-2160p.webm", root.display()),
        audio: Some(format!("file://{}/silence.m4a", root.display())),
        live: false,
        bitrate: 40_000_000,
        mode: String::new(),
        ladder: vec![],
        alternatives: vec![],
        control,
    };
    let status = Status::default();
    let snapshot = status.clone();
    let (tx, rx) = mpsc::channel();
    let target = Arc::new(Target {
        adapter: 0,
        context: 0,
        present: show,
        release,
    });
    let worker = std::thread::spawn(move || pipeline::run(source, 8 << 30, rx, &snapshot, target));
    let start = Instant::now();
    while !worker.is_finished() && !status.lock().unwrap().ended && start.elapsed().as_secs() < 12 {
        std::thread::sleep(Duration::from_millis(50));
    }
    drop(tx);
    worker.join().unwrap().unwrap();
    let state = status.lock().unwrap();
    assert_eq!((state.width, state.height, state.fps), (3840, 2160, 60.));
    assert!(state.ended && state.position >= 1900 && state.rendered > 30);
    println!(
        "2160p60 sink callbacks: {}, elapsed: {:?}",
        state.rendered,
        start.elapsed()
    );
}

#[test]
#[ignore = "requires WATCHTO_FIXTURE with generated local 59.94fps media"]
fn real_muxed_and_split_playback() {
    let base = std::env::var("WATCHTO_FIXTURE").unwrap();
    let mut fixtures = vec![
        (format!("{base}.webm"), None),
        (
            format!("{base}-video.webm"),
            Some(format!("{base}-audio.webm")),
        ),
    ];
    if let Ok(url) = std::env::var("WATCHTO_ADAPTIVE") {
        fixtures.push((format!("{url}/stream.m3u8"), None));
        fixtures.push((format!("{url}/stream.mpd"), None));
    }
    for (uri, audio) in fixtures {
        println!("Fixture: {}", uri.rsplit('/').next().unwrap());
        let control = Control {
            playing: true,
            rate: 1.,
            volume: 0.25,
            seek: None,
            revision: 0,
            base_rate: None,
        };
        let source = Source {
            screen: false,
            screen_session: 0,
            uri,
            audio,
            live: false,
            bitrate: 500_000,
            mode: "software".to_owned(),
            alternatives: vec![],
            ladder: vec![
                Rendition {
                    bitrate: 500_000,
                    width: 320,
                    height: 180,
                    fps: 59.94,
                    codec: "avc1".into(),
                },
                Rendition {
                    bitrate: 2_000_000,
                    width: 1280,
                    height: 720,
                    fps: 59.94,
                    codec: "avc1".into(),
                },
            ],
            control,
        };
        let status = Status::default();
        let snapshot = status.clone();
        let (tx, rx) = mpsc::channel();
        let target = Arc::new(Target {
            adapter: 0,
            context: 0,
            present: show,
            release,
        });
        let worker =
            std::thread::spawn(move || pipeline::run(source, 8 << 30, rx, &snapshot, target));
        let start = Instant::now();
        let mut phase = 0;
        loop {
            std::thread::sleep(Duration::from_millis(40));
            let state = status.lock().unwrap();
            if worker.is_finished() {
                panic!("worker: {:?}", worker.join());
            }
            assert!(
                start.elapsed().as_secs() < 20,
                "phase {phase} position {} frames {} ready {}",
                state.position,
                state.rendered,
                state.ready
            );
            if phase == 0 && state.position > 350 && state.rendered > 5 {
                assert!((59.90..=60.0).contains(&state.fps));
                tx.send(Control {
                    playing: false,
                    ..control
                })
                .unwrap();
                phase = 1;
            } else if phase == 1 && !state.playing {
                for (revision, destination) in [(1, 2000), (2, 7500), (3, 11000)] {
                    tx.send(Control {
                        rate: 1.25,
                        seek: Some(destination),
                        revision,
                        ..control
                    })
                    .unwrap();
                }
                phase = 2;
            } else if phase == 2 && state.revision == 3 && state.ready && state.playing {
                assert!(
                    (10500..=12500).contains(&state.position),
                    "seek landed at {}",
                    state.position
                );
                phase = 3;
            } else if phase == 3 && state.ended {
                assert_eq!(state.revision, 3);
                assert!(state.position >= 13900 && state.rendered > 30);
                break;
            }
        }
        drop(tx);
        worker.join().unwrap().unwrap();
    }
}
