//! Dual-channel VU meter with RMS, peak, and analog-style ballistics.

/// Instantaneous and ballistic levels for one stereo block.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct VuLevels {
    /// Left ballistic RMS in `0.0..=1.0`.
    pub left_rms: f32,
    /// Right ballistic RMS in `0.0..=1.0`.
    pub right_rms: f32,
    /// Left peak hold in `0.0..=1.0`.
    pub left_peak: f32,
    /// Right peak hold in `0.0..=1.0`.
    pub right_peak: f32,
}

/// Stereo VU meter. RMS uses a 300 ms window; peaks attack immediately and decay.
#[derive(Clone, Debug)]
pub struct VuMeter {
    sample_rate: f32,
    left_ms: f32,
    right_ms: f32,
    left_rms: f32,
    right_rms: f32,
    left_peak: f32,
    right_peak: f32,
    window: usize,
    filled: usize,
    left_sq: Vec<f32>,
    right_sq: Vec<f32>,
    write: usize,
    sum_l: f32,
    sum_r: f32,
}

impl VuMeter {
    /// Create a meter for the given sample rate.
    pub fn new(sample_rate: f32) -> Self {
        let sample_rate = sample_rate.max(1.0);
        let window = ((sample_rate * 0.300).round() as usize).max(32);
        Self {
            sample_rate,
            left_ms: 0.0,
            right_ms: 0.0,
            left_rms: 0.0,
            right_rms: 0.0,
            left_peak: 0.0,
            right_peak: 0.0,
            window,
            filled: 0,
            left_sq: vec![0.0; window],
            right_sq: vec![0.0; window],
            write: 0,
            sum_l: 0.0,
            sum_r: 0.0,
        }
    }

    /// Reconfigure the RMS window for a new sample rate.
    pub fn set_sample_rate(&mut self, sample_rate: f32) {
        let sample_rate = sample_rate.max(1.0);
        if (sample_rate - self.sample_rate).abs() < 0.5 {
            return;
        }
        *self = Self::new(sample_rate);
    }

    /// Push interleaved frames. Mono input is copied to both channels.
    pub fn push_interleaved(&mut self, samples: &[f32], channels: usize) {
        if channels == 0 {
            return;
        }
        for frame in samples.chunks_exact(channels) {
            let left = frame[0];
            let right = if channels > 1 { frame[1] } else { left };
            self.push_frame(left, right);
        }
    }

    /// Current ballistic RMS and peak-hold levels.
    pub fn levels(&self) -> VuLevels {
        VuLevels {
            left_rms: self.left_rms.clamp(0.0, 1.0),
            right_rms: self.right_rms.clamp(0.0, 1.0),
            left_peak: self.left_peak.clamp(0.0, 1.0),
            right_peak: self.right_peak.clamp(0.0, 1.0),
        }
    }

    fn push_frame(&mut self, left: f32, right: f32) {
        let l2 = left * left;
        let r2 = right * right;
        self.sum_l += l2 - self.left_sq[self.write];
        self.sum_r += r2 - self.right_sq[self.write];
        self.left_sq[self.write] = l2;
        self.right_sq[self.write] = r2;
        self.write = (self.write + 1) % self.window;
        self.filled = (self.filled + 1).min(self.window);

        let n = self.filled.max(1) as f32;
        let inst_l = (self.sum_l.max(0.0) / n).sqrt();
        let inst_r = (self.sum_r.max(0.0) / n).sqrt();
        self.left_ms = inst_l;
        self.right_ms = inst_r;

        let dt = 1.0 / self.sample_rate;
        self.left_rms = follow(self.left_rms, inst_l, dt, 0.010, 0.300);
        self.right_rms = follow(self.right_rms, inst_r, dt, 0.010, 0.300);

        let peak_l = left.abs();
        let peak_r = right.abs();
        self.left_peak = if peak_l > self.left_peak {
            peak_l
        } else {
            follow(self.left_peak, peak_l, dt, 0.001, 0.450)
        };
        self.right_peak = if peak_r > self.right_peak {
            peak_r
        } else {
            follow(self.right_peak, peak_r, dt, 0.001, 0.450)
        };
    }
}

/// One-pole ballistic follower. Attack and release are time constants in seconds.
pub fn follow(current: f32, target: f32, dt: f32, attack: f32, release: f32) -> f32 {
    let tau = if target > current { attack } else { release }.max(1.0e-6);
    let coeff = 1.0 - (-dt.max(0.0) / tau).exp();
    current + (target - current) * coeff.clamp(0.0, 1.0)
}

/// RMS of a mono buffer.
pub fn rms(samples: &[f32]) -> f32 {
    if samples.is_empty() {
        return 0.0;
    }
    let sum: f32 = samples.iter().map(|s| s * s).sum();
    (sum / samples.len() as f32).sqrt()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn silence_reads_zero() {
        let mut meter = VuMeter::new(48_000.0);
        meter.push_interleaved(&[0.0; 2048], 2);
        let levels = meter.levels();
        assert!(levels.left_rms < 1.0e-4);
        assert!(levels.right_peak < 1.0e-4);
    }

    #[test]
    fn full_scale_sine_rms_near_reciprocal_sqrt_two() {
        let mut meter = VuMeter::new(48_000.0);
        let frames = 48_000;
        let mut pcm = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let sample = (2.0 * std::f32::consts::PI * 1_000.0 * i as f32 / 48_000.0).sin();
            pcm.push(sample);
            pcm.push(sample);
        }
        meter.push_interleaved(&pcm, 2);
        let levels = meter.levels();
        let expected = std::f32::consts::FRAC_1_SQRT_2;
        assert!(
            (levels.left_rms - expected).abs() < 0.05,
            "left rms {}",
            levels.left_rms
        );
        assert!(levels.left_peak > 0.95);
        assert!((rms(&pcm[..64]) - rms(&pcm[1..65])).abs() < 0.2);
    }

    #[test]
    fn attack_is_faster_than_release() {
        let dt = 1.0 / 48_000.0;
        let mut rising = 0.0;
        let mut falling = 1.0;
        for _ in 0..480 {
            rising = follow(rising, 1.0, dt, 0.010, 0.300);
            falling = follow(falling, 0.0, dt, 0.010, 0.300);
        }
        assert!(rising > 0.6, "attack {rising}");
        assert!(falling > 0.9, "release should still be high, got {falling}");
        assert!(rising > 1.0 - falling);
    }
}
