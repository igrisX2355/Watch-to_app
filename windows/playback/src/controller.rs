use libloading::Library;
use serde_json::{json, Value};
use std::ffi::{c_char, c_void, CStr, CString};
use std::ptr;

type Handle = *mut c_void;
#[repr(C)]
struct Event {
    kind: i32,
    error: i32,
    userdata: u64,
    data: Handle,
}

#[repr(C)]
union Payload {
    integer: i64,
    list: *const NodeList,
}

#[repr(C)]
struct Node {
    value: Payload,
    format: i32,
}

#[repr(C)]
struct NodeList {
    count: i32,
    values: *const Node,
    keys: *const *const c_char,
}

impl Node {
    unsafe fn entry(&self) -> Option<i64> {
        if self.format != 8 {
            return None;
        }
        let list = self.value.list.as_ref()?;
        for index in 0..list.count {
            let key = *list.keys.add(index as usize);
            let node = &*list.values.add(index as usize);
            if node.format == 4 && CStr::from_ptr(key) == c"playlist_entry_id" {
                return Some(node.value.integer);
            }
        }
        None
    }
}

#[repr(C)]
struct EndFile {
    reason: i32,
    error: i32,
    entry: i64,
}

#[derive(Debug, PartialEq)]
enum Playback {
    Idle,
    Pending(i64),
    Opening(i64),
    Ready(i64),
    Completed,
    Failed,
}

impl Playback {
    fn start(&mut self, entry: i64) {
        if *self == Self::Pending(entry) {
            *self = Self::Opening(entry);
        }
    }

    fn loaded(&mut self) {
        if let Self::Opening(entry) = *self {
            *self = Self::Ready(entry);
        }
    }

    fn end(&mut self, entry: i64, reason: i32) {
        if *self == Self::Opening(entry) || *self == Self::Ready(entry) {
            *self = if reason == 0 && *self == Self::Ready(entry) {
                Self::Completed
            } else {
                Self::Failed
            };
        }
    }
}

pub struct Controller {
    handle: Handle,
    destroy: unsafe extern "C" fn(Handle),
    command: unsafe extern "C" fn(Handle, *const *const c_char, *mut Node) -> i32,
    free_node: unsafe extern "C" fn(*mut Node),
    wait: unsafe extern "C" fn(Handle, f64) -> *const Event,
    get: unsafe extern "C" fn(Handle, *const c_char, i32, Handle) -> i32,
    playback: Playback,
    _library: Library,
}

impl Drop for Controller {
    fn drop(&mut self) {
        unsafe { (self.destroy)(self.handle) }
    }
}

impl Controller {
    unsafe fn new() -> Option<Box<Self>> {
        #[cfg(all(not(windows), debug_assertions))]
        if let Some(path) = std::env::var_os("WATCHTO_TEST_MPV") {
            return Self::open(path.into(), c"null");
        }
        #[cfg(windows)]
        let path = crate::bundle_dir()?.join("libmpv-2.dll");
        #[cfg(not(windows))]
        let path = std::env::current_exe().ok()?.with_file_name("libmpv-2.dll");
        Self::open(path, c"libmpv")
    }

    unsafe fn open(path: std::path::PathBuf, output: &CStr) -> Option<Box<Self>> {
        let library = Library::new(path).ok()?;
        let create = *library
            .get::<unsafe extern "C" fn() -> Handle>(b"mpv_create")
            .ok()?;
        let initialize = *library
            .get::<unsafe extern "C" fn(Handle) -> i32>(b"mpv_initialize")
            .ok()?;
        let option = *library
            .get::<unsafe extern "C" fn(Handle, *const c_char, *const c_char) -> i32>(
                b"mpv_set_option_string",
            )
            .ok()?;
        let destroy = *library.get(b"mpv_terminate_destroy").ok()?;
        let command = *library.get(b"mpv_command_ret").ok()?;
        let free_node = *library.get(b"mpv_free_node_contents").ok()?;
        let wait = *library.get(b"mpv_wait_event").ok()?;
        let get = *library.get(b"mpv_get_property").ok()?;
        let handle = create();
        if handle.is_null() {
            return None;
        }
        let player = Box::new(Self {
            handle,
            destroy,
            command,
            wait,
            get,
            free_node,
            playback: Playback::Idle,
            _library: library,
        });
        for (key, value) in [
            (c"config", c"no"),
            (c"load-scripts", c"no"),
            (c"ytdl", c"no"),
            (c"vo", output),
            (c"idle", c"yes"),
            (c"pause", c"yes"),
            (c"hwdec", c"auto-safe"),
            (c"cache", c"yes"),
            (c"cache-on-disk", c"no"),
            (c"cache-pause-initial", c"yes"),
            (c"network-timeout", c"12"),
            (c"video-sync", c"audio"),
            (c"framedrop", c"vo"),
            (c"demuxer-max-back-bytes", c"8388608"),
        ] {
            if option(handle, key.as_ptr(), value.as_ptr()) < 0 {
                return None;
            }
        }
        (initialize(handle) >= 0).then_some(player)
    }

    fn number(&self, key: &CStr) -> f64 {
        let mut value = 0.0f64;
        let result = unsafe {
            (self.get)(
                self.handle,
                key.as_ptr(),
                5,
                ptr::addr_of_mut!(value).cast(),
            )
        };
        if result >= 0 && value.is_finite() {
            value
        } else {
            0.0
        }
    }

    fn flag(&self, key: &CStr) -> bool {
        let mut value = 0i32;
        unsafe {
            (self.get)(
                self.handle,
                key.as_ptr(),
                3,
                ptr::addr_of_mut!(value).cast(),
            ) >= 0
                && value != 0
        }
    }

    fn send(&mut self, args: &[Value]) -> bool {
        let Some(command) = args.first().and_then(Value::as_str) else {
            return false;
        };
        if !matches!(
            command,
            "loadfile" | "set" | "seek" | "stop" | "audio-add" | "sub-add" | "sub-remove"
        ) {
            return false;
        }
        let Some(strings) = args
            .iter()
            .map(|value| CString::new(value.as_str()?).ok())
            .collect::<Option<Vec<_>>>()
        else {
            return false;
        };
        let mut pointers = strings
            .iter()
            .map(|value| value.as_ptr())
            .collect::<Vec<_>>();
        pointers.push(ptr::null());
        if command != "loadfile" {
            let ok =
                unsafe { (self.command)(self.handle, pointers.as_ptr(), ptr::null_mut()) >= 0 };
            if ok && command == "stop" {
                self.playback = Playback::Idle;
            }
            return ok;
        }
        self.playback = Playback::Failed;
        let mut result = Node {
            value: Payload { integer: 0 },
            format: 0,
        };
        unsafe {
            if (self.command)(self.handle, pointers.as_ptr(), &mut result) < 0 {
                return false;
            }
            let entry = result.entry();
            (self.free_node)(&mut result);
            if let Some(id) = entry {
                self.playback = Playback::Pending(id);
                return true;
            }
        }
        false
    }

    fn snapshot(&mut self) -> Value {
        loop {
            let event = unsafe { &*(self.wait)(self.handle, 0.0) };
            match event.kind {
                0 => break,
                1 | 24 => self.playback = Playback::Failed,
                6 if !event.data.is_null() => {
                    self.playback.start(unsafe { *event.data.cast::<i64>() })
                }
                7 if !event.data.is_null() => {
                    let end = unsafe { &*event.data.cast::<EndFile>() };
                    self.playback.end(end.entry, end.reason);
                }
                8 => self.playback.loaded(),
                _ => (),
            }
        }
        match self.playback {
            Playback::Failed => return json!({"error":true}),
            Playback::Completed => return json!({"completed":true}),
            Playback::Ready(_) => (),
            _ => return json!({}),
        }
        json!({"width":self.number(c"dwidth"),"height":self.number(c"dheight"),"position":self.number(c"time-pos"),"duration":self.number(c"duration"),
            "buffer":self.number(c"demuxer-cache-time"),"buffering":self.flag(c"paused-for-cache"),"percentage":self.number(c"cache-buffering-state"),
            "playing":!self.flag(c"pause"),"sampleRate":self.number(c"audio-params/samplerate"),"avsync":self.number(c"avsync"),
            "fps":self.number(c"container-fps"),"dropped":self.number(c"frame-drop-count")})
    }
}

#[no_mangle]
pub unsafe extern "C" fn watchto_player_create_v1(out: *mut Handle) -> *mut Controller {
    if out.is_null() {
        return ptr::null_mut();
    }
    let Some(player) = Controller::new() else {
        return ptr::null_mut();
    };
    *out = player.handle;
    Box::into_raw(player)
}

#[no_mangle]
pub unsafe extern "C" fn watchto_player_call_v1(
    player: *mut Controller,
    input: *const c_char,
) -> *mut c_char {
    let Some(player) = player.as_mut() else {
        return ptr::null_mut();
    };
    if input.is_null() {
        return ptr::null_mut();
    }
    let Ok(args) = serde_json::from_slice::<Vec<Value>>(CStr::from_ptr(input).to_bytes()) else {
        return ptr::null_mut();
    };
    let result = if args.is_empty() {
        player.snapshot()
    } else {
        json!({"ok":player.send(&args)})
    };
    CString::new(result.to_string())
        .unwrap_or_default()
        .into_raw()
}

#[no_mangle]
pub unsafe extern "C" fn watchto_player_destroy_v1(player: *mut Controller) {
    if !player.is_null() {
        drop(Box::from_raw(player));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    #[ignore = "requires the packaged libmpv runtime"]
    fn bundled_controller_playback() {
        let path = std::env::var_os("WATCHTO_TEST_MPV").unwrap();
        let mut player = unsafe { Controller::open(path.into(), c"null") }.unwrap();
        let fixtures = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../test/fixtures");
        let video = fixtures.join("blank-2160p.webm");
        let audio = fixtures.join("silence.m4a");
        let wait_for = |player: &mut Controller, condition: fn(&Value) -> bool| {
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(15);
            loop {
                let data = player.snapshot();
                assert!(data.get("error").is_none(), "controller playback failed");
                if condition(&data) {
                    break;
                }
                assert!(
                    std::time::Instant::now() < deadline,
                    "last snapshot: {data}"
                );
                std::thread::sleep(std::time::Duration::from_millis(25));
            }
        };
        assert!(player.send(&[json!("set"), json!("ao"), json!("null")]));
        #[cfg(not(windows))]
        assert!(player.send(&[json!("set"), json!("hwdec"), json!("no")]));
        for _ in 0..2 {
            assert!(player.send(&[
                json!("loadfile"),
                json!(video),
                json!("replace"),
                json!("-1"),
                json!("pause=yes")
            ]));
        }
        wait_for(&mut player, |data| {
            data["height"].as_f64() == Some(2160.0)
                && data["fps"]
                    .as_f64()
                    .is_some_and(|fps| (fps - 60.0).abs() < 0.1)
        });
        assert!(player.send(&[json!("audio-add"), json!(audio), json!("select")]));
        wait_for(&mut player, |data| {
            data["sampleRate"].as_f64() == Some(48000.0)
        });
        assert!(player.send(&[json!("set"), json!("pause"), json!("no")]));
        wait_for(&mut player, |data| {
            data["position"].as_f64().unwrap_or_default() >= 0.2
        });
        assert!(player.send(&[json!("seek"), json!("1"), json!("absolute+exact")]));
        assert!(player.send(&[json!("stop")]));
        assert_eq!(player.snapshot(), json!({}));

        let ([video, audio], stop) = crate::rt().unwrap().block_on(crate::relay::fixture_relay());
        let edl = format!(
            "edl://!no_clip;!no_chapters;%{}%{video};!new_stream;!no_clip;!no_chapters;%{}%{audio}",
            video.len(),
            audio.len()
        );
        assert!(player.send(&[
            json!("loadfile"),
            json!(edl),
            json!("replace"),
            json!("-1"),
            json!("pause=yes")
        ]));
        wait_for(&mut player, |data| {
            data["height"].as_f64() == Some(2160.0)
                && data["fps"]
                    .as_f64()
                    .is_some_and(|fps| (fps - 60.0).abs() < 0.1)
                && data["sampleRate"].as_f64() == Some(48000.0)
        });
        assert!(player.send(&[json!("set"), json!("pause"), json!("no")]));
        wait_for(&mut player, |data| {
            data["position"].as_f64().unwrap_or_default() >= 0.2
        });
        assert!(player.send(&[json!("stop")]));
        stop.cancel();
    }

    #[test]
    fn playlist_entry_from_command_result() {
        let keys = [c"other".as_ptr(), c"playlist_entry_id".as_ptr()];
        let values = [1, i64::MAX].map(|integer| Node {
            value: Payload { integer },
            format: 4,
        });
        let list = NodeList {
            count: 2,
            values: values.as_ptr(),
            keys: keys.as_ptr(),
        };
        let mut result = Node {
            value: Payload { list: &list },
            format: 8,
        };
        assert_eq!(unsafe { result.entry() }, Some(i64::MAX));
        result.format = 7;
        assert_eq!(unsafe { result.entry() }, None);
    }

    #[test]
    fn replacement_ignores_old_start_load_and_failure() {
        let mut state = Playback::Pending(12);
        state.start(11);
        state.loaded();
        state.end(11, 4);
        assert_eq!(state, Playback::Pending(12));
        state.start(12);
        state.loaded();
        state.end(11, 0);
        assert_eq!(state, Playback::Ready(12));
        state.end(12, 0);
        state.end(12, 4);
        assert_eq!(state, Playback::Completed);
    }

    #[test]
    fn stop_and_failed_open_cannot_be_revived() {
        let mut state = Playback::Idle;
        state.start(2);
        state.loaded();
        state.end(2, 2);
        assert_eq!(state, Playback::Idle);
        state = Playback::Pending(3);
        state.start(3);
        state.end(3, 4);
        state.loaded();
        assert_eq!(state, Playback::Failed);
    }
}
