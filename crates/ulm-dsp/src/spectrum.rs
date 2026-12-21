//! Spectrum analyzer feeding the compact visualizer.

use crate::fft::fft_radix2;

/// Analyzer construction errors.
#[derive(Debug, thiserror::Error, PartialEq)]
pub enum SpectrumError {
    /// FFT size must be a power of two and at least 32.
    #[error("fft size must be a power of two and at least 32")]
    InvalidFftSize,
}

/// Sliding-window spectrum analyzer. Mixes interleaved input to mono.
#[derive(Clone, Debug)]
pub struct SpectrumAnalyzer {
    fft_size: usize,
    ring: Vec<f32>,
    write: usize,
    filled: usize,
    window: Vec<f32>,
    re: Vec<f32>,
    im: Vec<f32>,
}

impl SpectrumAnalyzer {
    /// Create an analyzer with the given FFT size (power of two, ≥ 32).
    pub fn new(fft_size: usize) -> Result<Self, SpectrumError> {
        if fft_size < 32 || !fft_size.is_power_of_two() {
            return Err(SpectrumError::InvalidFftSize);
        }
        let window = hann(fft_size);
        Ok(Self {
            fft_size,
            ring: vec![0.0; fft_size],
            write: 0,
            filled: 0,
            window,
            re: vec![0.0; fft_size],
            im: vec![0.0; fft_size],
        })
    }

    /// FFT size.
    pub fn fft_size(&self) -> usize {
        self.fft_size
    }

    /// Push interleaved samples. Extra channels are averaged to mono.
    pub fn push_interleaved(&mut self, samples: &[f32], channels: usize) {
        if channels == 0 {
            return;
        }
        for frame in samples.chunks_exact(channels) {
            let mono = frame.iter().copied().sum::<f32>() / channels as f32;
            self.ring[self.write] = mono;
            self.write = (self.write + 1) % self.fft_size;
            self.filled = (self.filled + 1).min(self.fft_size);
        }
    }

    /// Magnitude spectrum of the latest window, length `fft_size / 2`.
    /// Values are linear magnitudes, not dB.
    pub fn magnitudes(&mut self) -> Vec<f32> {
        self.compute();
        let half = self.fft_size / 2;
        (0..half)
            .map(|i| (self.re[i] * self.re[i] + self.im[i] * self.im[i]).sqrt())
            .collect()
    }

    /// Reduce the spectrum to `bands` visualizer bars in `0.0..=1.0`.
    /// Band edges are logarithmic so bass and treble both read clearly.
    pub fn bars(&mut self, bands: usize, sample_rate: f32) -> Vec<f32> {
        let bands = bands.max(1);
        self.compute();
        let half = self.fft_size / 2;
        let nyquist = (sample_rate * 0.5).max(1.0);
        let min_hz = 30.0f32;
        let mut out = vec![0.0; bands];

        for (b, slot) in out.iter_mut().enumerate() {
            let t0 = b as f32 / bands as f32;
            let t1 = (b + 1) as f32 / bands as f32;
            let f0 = min_hz * (nyquist / min_hz).powf(t0);
            let f1 = min_hz * (nyquist / min_hz).powf(t1);
            let i0 = hz_to_bin(f0, sample_rate, self.fft_size).min(half - 1);
            let i1 = hz_to_bin(f1, sample_rate, self.fft_size).clamp(i0 + 1, half);
            let mut peak = 0.0f32;
            for i in i0..i1 {
                let mag = (self.re[i] * self.re[i] + self.im[i] * self.im[i]).sqrt();
                peak = peak.max(mag);
            }
            // Gentle log compression so quiet material still moves the bars.
            let norm = (peak / (self.fft_size as f32 * 0.25)).clamp(0.0, 1.0);
            *slot = (norm.sqrt()).clamp(0.0, 1.0);
        }
        out
    }

    fn compute(&mut self) {
        let n = self.fft_size;
        for i in 0..n {
            let idx = (self.write + i) % n;
            let sample = if self.filled < n && i >= self.filled {
                0.0
            } else {
                self.ring[idx]
            };
            self.re[i] = sample * self.window[i];
            self.im[i] = 0.0;
        }
        fft_radix2(&mut self.re, &mut self.im);
    }
}

fn hann(n: usize) -> Vec<f32> {
    (0..n)
        .map(|i| {
            let x = 2.0 * std::f32::consts::PI * i as f32 / (n as f32 - 1.0);
            0.5 - 0.5 * x.cos()
        })
        .collect()
}

fn hz_to_bin(hz: f32, sample_rate: f32, fft_size: usize) -> usize {
    ((hz / sample_rate) * fft_size as f32).round() as usize
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_bad_fft_size() {
        assert_eq!(
            SpectrumAnalyzer::new(30).unwrap_err(),
            SpectrumError::InvalidFftSize
        );
    }

    #[test]
    fn detects_tone_near_expected_bin() {
        let sr = 8_192.0;
        let fft = 256;
        let freq = 1_024.0; // bin 32
        let mut analyzer = SpectrumAnalyzer::new(fft).unwrap();
        let frames = fft * 2;
        let samples: Vec<f32> = (0..frames)
            .map(|i| (2.0 * std::f32::consts::PI * freq * i as f32 / sr).sin())
            .collect();
        analyzer.push_interleaved(&samples, 1);
        let mags = analyzer.magnitudes();
        let (peak_bin, _) = mags
            .iter()
            .enumerate()
            .max_by(|a, b| a.1.partial_cmp(b.1).unwrap())
            .unwrap();
        let expected = (freq / sr * fft as f32).round() as usize;
        assert!(
            peak_bin.abs_diff(expected) <= 1,
            "peak {peak_bin}, expected {expected}"
        );
    }

    #[test]
    fn bars_are_normalized() {
        let mut analyzer = SpectrumAnalyzer::new(128).unwrap();
        let samples: Vec<f32> = (0..256).map(|i| ((i as f32) * 0.2).sin() * 0.8).collect();
        analyzer.push_interleaved(&samples, 1);
        let bars = analyzer.bars(19, 44_100.0);
        assert_eq!(bars.len(), 19);
        assert!(bars.iter().all(|b| (0.0..=1.0).contains(b)));
        assert!(bars.iter().any(|b| *b > 0.05));
    }
}
