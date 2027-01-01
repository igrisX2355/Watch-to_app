use super::*;

/// Contains only fixed categories and numeric backend codes, never device names.
#[derive(Default)]
pub(super) struct Health {
    state: Mutex<Value>,
    pub callbacks: AtomicU32,
    pub level: AtomicU32,
}

impl Health {
    pub fn state(&self, state: &'static str) {
        self.state.lock().unwrap()["phase"] = json!(state);
    }
    pub fn configured(&self, rate: u32, channels: u16, format: &str, default: bool) {
        *self.state.lock().unwrap() = json!({"phase":"opening","rate":rate,
            "channels":channels,"format":format,"default":default});
        self.callbacks.store(0, Ordering::Relaxed);
        self.level.store(0, Ordering::Relaxed);
    }
    pub fn error(&self, stage: &'static str, detail: &str) {
        let category = if detail.contains("0x80070005") {
            "ACCESS_DENIED"
        } else if detail.contains("0x88890004") { "DEVICE_INVALIDATED" }
        else if detail.contains("0x8889000A") { "DEVICE_IN_USE" }
        else { "ENDPOINT_FAILED" };
        let code = detail.split("0x").skip(1).find_map(|s| {
            let value: String = s.chars().take_while(|c| c.is_ascii_hexdigit()).take(8).collect();
            (value.len() == 8).then(|| u32::from_str_radix(&value, 16).ok()).flatten()
        });
        let mut state = self.state.lock().unwrap();
        state["phase"] = json!("failed"); state["category"] = json!(category);
        state["stage"] = json!(stage); state["code"] = json!(code);
    }
    pub fn snapshot(&self) -> Value {
        let mut value = self.state.lock().unwrap().clone();
        value["callbacks"] = json!(self.callbacks.load(Ordering::Relaxed));
        value["level"] = json!(self.level.load(Ordering::Relaxed) as f64 / 1000000.);
        value
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn endpoint_failures_keep_stage_and_code_without_private_details() {
        let health = Health::default();
        health.configured(48000, 2, "f32", false);
        health.error("build", "private device label backend HRESULT 0x80070005");
        let state = health.snapshot();
        assert_eq!(state["category"], "ACCESS_DENIED");
        assert_eq!(state["code"], 0x80070005u32);
        assert_eq!(state["stage"], "build");
        assert!(!state.to_string().contains("private"));
        health.state("running");
        assert_eq!(health.snapshot()["phase"], "running");
    }
}
