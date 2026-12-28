pub(super) struct RateConverter {
    input: u32,
    output: u32,
    filled: u32,
    total: f32,
}

impl RateConverter {
    pub(super) fn new(input: u32, output: u32) -> Self {
        assert!(input > 0 && output > 0);
        Self { input, output, filled: 0, total: 0.0 }
    }

    pub(super) fn push(&mut self, sample: f32, mut emit: impl FnMut(f32)) {
        if self.input == self.output {
            emit(sample);
            return;
        }
        let mut remaining = self.output;
        while remaining > 0 {
            let ticks = remaining.min(self.input - self.filled);
            self.total += sample * ticks as f32;
            self.filled += ticks;
            remaining -= ticks;
            if self.filled == self.input {
                emit(self.total / self.input as f32);
                self.filled = 0;
                self.total = 0.0;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn capture_and_playback_preserve_duration_across_callbacks() {
        for rate in [8000, 16000, 22050, 32000, 44100, 48000, 96000, 192000] {
            let mut capture = RateConverter::new(rate, 48000);
            let mut playback = RateConverter::new(48000, rate);
            let mut captured = 0;
            let mut rendered = 0;
            for _ in 0..rate {
                capture.push(0.25, |sample| {
                    assert_eq!(sample, 0.25);
                    captured += 1;
                    playback.push(sample, |_| rendered += 1);
                });
            }
            assert_eq!(captured, 50 * 960);
            assert_eq!(rendered, rate);
        }
    }

    #[test]
    fn downsampling_averages_instead_of_discarding_samples() {
        let mut rate = RateConverter::new(96000, 48000);
        let mut output = Vec::new();
        for sample in [1.0, -1.0, 0.25, 0.75] {
            rate.push(sample, |value| output.push(value));
        }
        assert_eq!(output, [0.0, 0.5]);
    }
}
