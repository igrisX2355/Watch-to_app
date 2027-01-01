mod buffer;
mod capture;
mod pipeline;
mod screen;
#[cfg(test)]
mod tests;

use serde::{Deserialize, Serialize};
use std::{
    ffi::{c_char, CStr},
    sync::{atomic::{AtomicBool, Ordering}, mpsc, Arc, Mutex, TryLockError},
};

#[derive(Deserialize)]
struct Source {
    uri: String,
    audio: Option<String>,
    live: bool,
    #[serde(default)]
    screen: bool,
    #[serde(default)]
    screen_session: i64,
    bitrate: u64,
    control: Control,
    #[serde(default)]
    mode: String,
    #[serde(default)]
    ladder: Vec<Rendition>,
    #[serde(default)]
    alternatives: Vec<ManualRoute>,
}

#[derive(Deserialize)]
struct ManualRoute {
    uri: String,
    rendition: Rendition,
}

#[derive(Deserialize)]
struct Rendition {
    bitrate: u32,
    height: u32,
    #[serde(default)]
    width: u32,
    #[serde(default)]
    fps: f64,
    codec: String,
}

#[derive(Deserialize, Clone, Copy)]
struct Control {
    playing: bool,
    rate: f64,
    volume: f64,
    seek: Option<u64>,
    #[serde(default)]
    revision: u64,
    #[serde(default)]
    base_rate: Option<f64>,
}

#[derive(Default, Serialize)]
struct Snapshot {
    revision: u64,
    phase: &'static str,
    decoder: String,
    bandwidth: u32,
    seek_ms: u64,
    first_frame_ms: Option<u64>,
    ready: bool,
    playing: bool,
    position: u64,
    duration: u64,
    buffered: u64,
    low: bool,
    percent: i32,
    ended: bool,
    error: Option<&'static str>,
    error_domain: Option<String>,
    error_code: Option<i32>,
    error_element: Option<String>,
    width: i32,
    height: i32,
    fps: f64,
    rendered: u64,
    dropped: u64,
    screen_decode_ms: Option<u64>,
}

type Status = Arc<Mutex<Snapshot>>;
type Present = extern "C" fn(usize, *mut std::ffi::c_void, u32, u32, u32) -> bool;

struct Target {
    adapter: i64,
    context: usize,
    present: Present,
    release: extern "C" fn(usize),
}

impl Drop for Target {
    fn drop(&mut self) {
        (self.release)(self.context);
    }
}

pub struct Session {
    tx: mpsc::Sender<Control>,
    status: Status,
    closed: Arc<AtomicBool>,
}

static ACTIVE: Mutex<()> = Mutex::new(());

impl Drop for Session {
    fn drop(&mut self) { self.closed.store(true, Ordering::Release); }
}

#[no_mangle]
pub extern "C" fn comparison_warm() {
    std::thread::spawn(|| {
        let _ = gst::init();
    });
}

#[no_mangle]
pub unsafe extern "C" fn comparison_open(
    json: *const c_char,
    available: u64,
    adapter: i64,
    context: usize,
    present: Present,
    release: extern "C" fn(usize),
) -> *mut Session {
    let target = Target {
        adapter,
        context,
        present,
        release,
    };
    let Ok(source) = serde_json::from_slice::<Source>(CStr::from_ptr(json).to_bytes()) else {
        return std::ptr::null_mut();
    };
    let (tx, rx) = mpsc::channel();
    let status = Status::default();
    let closed = Arc::new(AtomicBool::new(false));
    let session = Box::new(Session {
        tx,
        status: status.clone(),
        closed: closed.clone(),
    });
    std::thread::spawn(move || {
        // Switching rooms can retire a queued player before the old decoder
        // shuts down. Release that player's texture without starting it later.
        let _active = loop {
            if closed.load(Ordering::Acquire) { return; }
            match ACTIVE.try_lock() {
                Ok(guard) => break guard,
                Err(TryLockError::Poisoned(error)) => break error.into_inner(),
                Err(TryLockError::WouldBlock) => std::thread::sleep(std::time::Duration::from_millis(5)),
            }
        };
        if closed.load(Ordering::Acquire) { return; }
        let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            pipeline::run(source, available, rx, &status, Arc::new(target))
        }))
        .unwrap_or(Err("RUNTIME"));
        if let Err(reason) = result {
            status.lock().unwrap().error.get_or_insert(reason);
        }
    });
    Box::into_raw(session)
}

#[no_mangle]
pub unsafe extern "C" fn comparison_control(session: &Session, json: *const c_char) -> bool {
    let Ok(command) = serde_json::from_slice(CStr::from_ptr(json).to_bytes()) else {
        return false;
    };
    session.tx.send(command).is_ok()
}

#[no_mangle]
pub unsafe extern "C" fn comparison_status(
    session: &Session,
    output: *mut u8,
    size: usize,
) -> bool {
    let Ok(data) = serde_json::to_vec(&*session.status.lock().unwrap()) else {
        return false;
    };
    if data.len() >= size {
        return false;
    }
    std::ptr::copy_nonoverlapping(data.as_ptr(), output, data.len());
    *output.add(data.len()) = 0;
    true
}

#[no_mangle]
pub unsafe extern "C" fn comparison_close(session: *mut Session) {
    drop(Box::from_raw(session));
}
