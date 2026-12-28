#[derive(Debug, PartialEq)]
pub struct Buffer {
    pub forward: u64,
    pub reserve: u64,
    pub low: u64,
    pub startup: u64,
    pub resume: u64,
    pub bytes: i32,
}

impl Buffer {
    pub fn new(live: bool, bitrate: u64, rate: f64, available: u64) -> Self {
        let seconds = |value: f64| (value * rate.clamp(0.45, 2.1) * 1000.).ceil() as u64;
        let cap = (available / 8).clamp(16 << 20, (if live { 32 } else { 384 }) << 20);
        let bits = if bitrate == 0 {
            32_000_000
        } else {
            bitrate.min(1_000_000_000)
        };
        let forward = if live { 8000 } else { seconds(45.) }
            .min(cap * 8000 / bits)
            .max(1);
        Self {
            forward,
            reserve: seconds(30.).min(forward),
            low: seconds(5.).min(forward),
            startup: seconds(2.).min(forward),
            resume: seconds(3.).min(forward),
            bytes: (forward * bits / 8000).clamp(4 << 20, cap) as i32,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reserve_scales_with_speed_but_not_past_memory_limit() {
        let normal = Buffer::new(false, 40_000_000, 1., 8 << 30);
        assert_eq!(
            (normal.startup, normal.resume, normal.low),
            (2000, 3000, 5000)
        );
        assert_eq!(
            (normal.reserve, normal.forward, normal.bytes),
            (30000, 45000, 225_000_000)
        );
        let fast = Buffer::new(false, 20_000_000, 2., 8 << 30);
        assert_eq!(
            (fast.startup, fast.reserve, fast.forward),
            (4000, 60000, 90000)
        );
        let limited = Buffer::new(false, 80_000_000, 1., 512 << 20);
        assert!(limited.bytes <= 64 << 20 && limited.forward < 7000);
        assert_eq!(Buffer::new(true, 0, 2., 8 << 30).forward, 8000);
    }
}
