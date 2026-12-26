use std::sync::OnceLock;

mod mpv_stream;

static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();

pub(crate) fn rt() -> &'static tokio::runtime::Runtime {
    RT.get_or_init(|| tokio::runtime::Runtime::new().expect("tokio runtime"))
}
