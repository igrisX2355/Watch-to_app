mod catalog;
mod controller;
mod extractor;
#[path = "../opening.rs"]
mod opening;
mod relay;
mod rusttube;
mod streams;

use serde_json::{json, Value};
use std::{
    collections::HashMap,
    ffi::{c_char, CStr, CString},
    sync::{
        atomic::{AtomicU16, Ordering},
        mpsc, Arc, Mutex, OnceLock,
    },
    time::Duration,
};
type Result<T> = std::result::Result<T, &'static str>;

#[cfg(windows)]
fn bundle_dir() -> Option<std::path::PathBuf> {
    use std::{ffi::OsString, os::windows::ffi::OsStringExt, path::PathBuf};
    use windows_sys::Win32::System::LibraryLoader::{GetModuleFileNameW, GetModuleHandleW};
    let name: Vec<_> = "watchto_playback.dll\0".encode_utf16().collect();
    let module = unsafe { GetModuleHandleW(name.as_ptr()) };
    if module.is_null() {
        return None;
    }
    let mut path = vec![0u16; 32768];
    let len = unsafe { GetModuleFileNameW(module, path.as_mut_ptr(), path.len() as u32) } as usize;
    if len == 0 || len >= path.len() {
        return None;
    }
    let file = PathBuf::from(OsString::from_wide(&path[..len]));
    Some(file.parent()?.to_owned())
}

fn client() -> Result<&'static reqwest::Client> {
    static CLIENT: OnceLock<Result<reqwest::Client>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            reqwest::Client::builder()
                .timeout(Duration::from_secs(7))
                .redirect(reqwest::redirect::Policy::none())
                .build()
                .map_err(|_| "RUNTIME")
        })
        .as_ref()
        .map_err(|err| *err)
}
fn network(error: reqwest::Error) -> &'static str {
    if error.is_timeout() {
        "TIMEOUT"
    } else {
        "NETWORK"
    }
}
async fn read(mut response: reqwest::Response, limit: usize) -> Result<Vec<u8>> {
    match response.status().as_u16() {
        200 => (),
        401 | 403 => return Err("LOGIN_REQUIRED"),
        404 | 410 => return Err("UNAVAILABLE"),
        429 => return Err("RATE_LIMITED"),
        _ => return Err("NETWORK"),
    }
    let mut bytes = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(network)? {
        if chunk.len() > limit - bytes.len() {
            return Err("INVALID_RESPONSE");
        }
        bytes.extend_from_slice(&chunk);
    }
    Ok(bytes)
}
async fn dispatch(args: Value) -> Result<Value> {
    match args["method"].as_str() {
        Some("trending" | "search") => catalog::search(&args).await,
        Some("resolve" | "resolveTracks" | "resolveHls" | "invalidate") => {
            streams::resolve(&args).await
        }
        _ => Err("INVALID_REQUEST"),
    }
}
struct Job {
    task: tokio::task::JoinHandle<()>,
    result: mpsc::Receiver<String>,
    relay: Option<Arc<AtomicU16>>,
    stop: tokio_util::sync::CancellationToken,
}
impl Drop for Job {
    fn drop(&mut self) {
        self.stop.cancel();
        self.task.abort();
    }
}
fn jobs() -> &'static Mutex<HashMap<u64, Job>> {
    static JOBS: OnceLock<Mutex<HashMap<u64, Job>>> = OnceLock::new();
    JOBS.get_or_init(|| Mutex::new(HashMap::new()))
}
fn rt() -> Option<&'static tokio::runtime::Runtime> {
    static RT: OnceLock<Option<tokio::runtime::Runtime>> = OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .ok()
    })
    .as_ref()
}
#[no_mangle]
pub unsafe extern "C" fn watchto_start_v1(input: *const c_char) -> u64 {
    use std::sync::atomic::{AtomicU64, Ordering};
    static NEXT: AtomicU64 = AtomicU64::new(1);
    if input.is_null() {
        return 0;
    }
    let bytes = CStr::from_ptr(input).to_bytes();
    if bytes.len() > 65536 {
        return 0;
    }
    let Ok(args) = serde_json::from_slice::<Value>(bytes) else {
        return 0;
    };
    let Some(rt) = rt() else {
        return 0;
    };
    let Ok(mut pending) = jobs().lock() else {
        return 0;
    };
    if pending.len() >= 16 {
        return 0;
    }
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    let (sender, result) = mpsc::channel();
    let stop = tokio_util::sync::CancellationToken::new();
    let relay = (args["method"] == "prepare").then(|| Arc::new(AtomicU16::new(0)));
    let status = relay.clone();
    let cancelled = stop.clone();
    let task = rt.spawn(async move {
        if let Some(status) = status {
            if let Err(error) = relay::serve(args, &sender, status, cancelled).await {
                let _ = sender.send(json!({"error":error}).to_string());
            }
            return;
        }
        let seconds = match args["method"].as_str() {
            Some("resolve" | "resolveTracks" | "resolveHls") => 18,
            _ => 9,
        };
        let response = match tokio::time::timeout(Duration::from_secs(seconds), dispatch(args))
            .await
            .unwrap_or(Err("TIMEOUT"))
        {
            Ok(data) => json!({"data":data}),
            Err(error) => json!({"error":error}),
        };
        let _ = sender.send(response.to_string());
    });
    pending.insert(
        id,
        Job {
            task,
            result,
            relay,
            stop,
        },
    );
    id
}
#[no_mangle]
pub extern "C" fn watchto_poll_v1(id: u64) -> *mut c_char {
    let mut pending = jobs().lock().unwrap_or_else(|err| err.into_inner());
    let message = match pending.get(&id).map(|job| job.result.try_recv()) {
        Some(Err(mpsc::TryRecvError::Empty)) => return std::ptr::null_mut(),
        Some(Ok(text)) => text,
        _ => r#"{"error":"RUNTIME"}"#.to_owned(),
    };
    if pending.get(&id).is_some_and(|job| job.relay.is_none()) {
        pending.remove(&id);
    }
    CString::new(message).unwrap_or_default().into_raw()
}
#[no_mangle]
pub extern "C" fn watchto_status_v1(id: u64) -> u16 {
    jobs()
        .lock()
        .ok()
        .and_then(|jobs| {
            jobs.get(&id)?
                .relay
                .as_ref()
                .map(|status| status.load(Ordering::Relaxed))
        })
        .unwrap_or_default()
}
#[no_mangle]
pub extern "C" fn watchto_cancel_v1(id: u64) {
    if let Ok(mut pending) = jobs().lock() {
        pending.remove(&id);
    }
}
#[no_mangle]
pub unsafe extern "C" fn watchto_free_v1(message: *mut c_char) {
    if !message.is_null() {
        drop(CString::from_raw(message));
    }
}
