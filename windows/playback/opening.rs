const OPENING_SEGMENTS: usize = 3;
const MAX_OPENING: usize = OPENING_SEGMENTS + 2;

pub(crate) fn opening_media(durations: &[f64], start: f64) -> Vec<u32> {
    let mut selected = Vec::with_capacity(MAX_OPENING);
    let mut segments = 0;
    let mut first = true;
    let mut at = 0.0;
    for (index, &duration) in durations.iter().enumerate() {
        if duration == 0.0 {
            if index != 0 {
                return Vec::new();
            }
        } else {
            if !duration.is_finite() || duration < 0.0 {
                return Vec::new();
            }
            at += duration;
            if at <= start {
                if std::mem::take(&mut first) {
                    selected.push(index as u32);
                }
                continue;
            }
            first = false;
            segments += 1;
        }
        selected.push(index as u32);
        if segments == OPENING_SEGMENTS {
            break;
        }
    }
    selected
}

#[no_mangle]
pub unsafe extern "C" fn watchto_opening_v1(
    durations: *const f64,
    length: usize,
    start_ms: u64,
    indices: *mut u32,
    capacity: usize,
) -> usize {
    if durations.is_null() || indices.is_null() || length > 60_000 || capacity < MAX_OPENING {
        return 0;
    }
    let items = std::slice::from_raw_parts(durations, length);
    let selected = opening_media(items, start_ms as f64 / 1000.0);
    std::ptr::copy_nonoverlapping(selected.as_ptr(), indices, selected.len());
    selected.len()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn includes_init_and_probe_on_resume() {
        let durations = [0.0, 2.0, 3.0, 1.5, 3.0, 2.0, 4.0, 5.0];
        assert_eq!(opening_media(&durations, 0.0), [0, 1, 2, 3]);
        assert_eq!(opening_media(&durations, 5.0), [0, 1, 3, 4, 5]);
        assert_eq!(opening_media(&durations[1..], 8.5), [0, 3, 4, 5]);
        assert_eq!(opening_media(&durations, 19.0), [0, 1, 7]);
    }

    #[test]
    fn malformed_timeline_or_short_output_is_rejected() {
        assert!(opening_media(&[2.0, f64::NAN], 0.0).is_empty());
        assert!(opening_media(&[0.0, 1.0, 0.0], 0.0).is_empty());
        let durations = [1.0; 9];
        let mut indices = [99; MAX_OPENING];
        unsafe {
            assert_eq!(
                watchto_opening_v1(durations.as_ptr(), 9, 3000, indices.as_mut_ptr(), 2),
                0
            );
            assert_eq!(
                watchto_opening_v1(durations.as_ptr(), 9, 3000, indices.as_mut_ptr(), 5),
                4
            );
        }
        assert_eq!(indices, [0, 3, 4, 5, 99]);
    }
}
