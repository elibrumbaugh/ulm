//! 10-band graphic equalizer with preamp.

use crate::biquad::{BiquadCoeffs, BiquadState};
use crate::db_to_linear;
use crate::presets::Preset;

/// Number of graphic EQ bands.
pub const BAND_COUNT: usize = 10;

/// Classic compact-player band centers, in hertz.
pub const BAND_FREQS_HZ: [f32; BAND_COUNT] = [
    60.0, 170.0, 310.0, 600.0, 1_000.0, 3_000.0, 6_000.0, 12_000.0, 14_000.0, 16_000.0,
];

/// Lowest slider position, in dB.
pub const GAIN_MIN_DB: f32 = -12.0;
/// Highest slider position, in dB.
pub const GAIN_MAX_DB: f32 = 12.0;

/// Q for each peaking section. ~1.4 keeps adjacent bands from fighting
/// while still giving each slider a distinct voice.
const BAND_Q: f32 = 1.41;

/// Errors from constructing or configuring an [`Equalizer`].
#[derive(Debug, thiserror::Error, PartialEq)]
pub enum EqError {
    /// Sample rate must be positive.
    #[error("sample rate must be positive")]
    InvalidSampleRate,
    /// Channel count must be at least 1.
    #[error("channel count must be at least 1")]
    InvalidChannelCount,
    /// Band index was outside `0..BAND_COUNT`.
    #[error("band index {0} is out of range")]
    InvalidBand(usize),
}

/// 10-band equalizer plus preamp. One instance processes one stream.
#[derive(Clone, Debug)]
pub struct Equalizer {
    sample_rate: f32,
    channels: usize,
    enabled: bool,
    preamp_db: f32,
    preamp_lin: f32,
    bands_db: [f32; BAND_COUNT],
    coeffs: [BiquadCoeffs; BAND_COUNT],
    state: Vec<[BiquadState; BAND_COUNT]>,
}

impl Equalizer {
    /// Create a flat equalizer for `channels` at `sample_rate`.
    pub fn new(sample_rate: f32, channels: usize) -> Result<Self, EqError> {
        if sample_rate <= 0.0 {
            return Err(EqError::InvalidSampleRate);
        }
        if channels == 0 {
            return Err(EqError::InvalidChannelCount);
        }
        let mut eq = Self {
            sample_rate,
            channels,
            enabled: true,
            preamp_db: 0.0,
            preamp_lin: 1.0,
            bands_db: [0.0; BAND_COUNT],
            coeffs: [BiquadCoeffs::bypass(); BAND_COUNT],
            state: vec![[BiquadState::default(); BAND_COUNT]; channels],
        };
        eq.recompute();
        Ok(eq)
    }

    /// Sample rate this instance was built for.
    pub fn sample_rate(&self) -> f32 {
        self.sample_rate
    }

    /// Channel count this instance was built for.
    pub fn channels(&self) -> usize {
        self.channels
    }

    /// Whether processing is applied. When disabled, [`Self::process_interleaved`] is a no-op.
    pub fn enabled(&self) -> bool {
        self.enabled
    }

    /// Enable or disable the equalizer without clearing slider values.
    pub fn set_enabled(&mut self, enabled: bool) {
        self.enabled = enabled;
    }

    /// Current preamp in dB.
    pub fn preamp_db(&self) -> f32 {
        self.preamp_db
    }

    /// Set preamp, clamped to [`GAIN_MIN_DB`]..=[`GAIN_MAX_DB`].
    pub fn set_preamp_db(&mut self, db: f32) {
        self.preamp_db = db.clamp(GAIN_MIN_DB, GAIN_MAX_DB);
        self.preamp_lin = db_to_linear(self.preamp_db);
    }

    /// Current band gains in dB.
    pub fn bands_db(&self) -> [f32; BAND_COUNT] {
        self.bands_db
    }

    /// Gain of a single band in dB.
    pub fn band_db(&self, index: usize) -> Result<f32, EqError> {
        self.bands_db
            .get(index)
            .copied()
            .ok_or(EqError::InvalidBand(index))
    }

    /// Set one band, clamped to [`GAIN_MIN_DB`]..=[`GAIN_MAX_DB`].
    pub fn set_band_db(&mut self, index: usize, db: f32) -> Result<(), EqError> {
        let slot = self
            .bands_db
            .get_mut(index)
            .ok_or(EqError::InvalidBand(index))?;
        *slot = db.clamp(GAIN_MIN_DB, GAIN_MAX_DB);
        self.coeffs[index] =
            BiquadCoeffs::peaking(self.sample_rate, BAND_FREQS_HZ[index], BAND_Q, *slot);
        Ok(())
    }

    /// Replace every band gain. Values are clamped.
    pub fn set_bands_db(&mut self, bands: [f32; BAND_COUNT]) {
        for (i, db) in bands.into_iter().enumerate() {
            let _ = self.set_band_db(i, db);
        }
    }

    /// Apply a named preset, including its preamp.
    pub fn apply_preset(&mut self, preset: &Preset) {
        self.set_preamp_db(preset.preamp_db);
        self.set_bands_db(preset.bands_db);
    }

    /// Reset sliders and filter state to flat.
    pub fn reset_flat(&mut self) {
        self.set_preamp_db(0.0);
        self.set_bands_db([0.0; BAND_COUNT]);
        self.reset_state();
    }

    /// Rebuild for a new sample rate or channel count, preserving slider values.
    pub fn reconfigure(&mut self, sample_rate: f32, channels: usize) -> Result<(), EqError> {
        if sample_rate <= 0.0 {
            return Err(EqError::InvalidSampleRate);
        }
        if channels == 0 {
            return Err(EqError::InvalidChannelCount);
        }
        self.sample_rate = sample_rate;
        self.channels = channels;
        self.state = vec![[BiquadState::default(); BAND_COUNT]; channels];
        self.recompute();
        Ok(())
    }

    /// Clear delay lines without changing slider values.
    pub fn reset_state(&mut self) {
        for ch in &mut self.state {
            for band in ch {
                band.reset();
            }
        }
    }

    /// Process interleaved frames in place. Length must be a multiple of `channels`.
    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.enabled || samples.is_empty() {
            return;
        }
        let channels = self.channels;
        debug_assert_eq!(samples.len() % channels, 0);

        let flat = self.preamp_db.abs() < 1.0e-4 && self.bands_db.iter().all(|g| g.abs() < 1.0e-4);
        if flat {
            return;
        }

        for frame in samples.chunks_exact_mut(channels) {
            for (ch, sample) in frame.iter_mut().enumerate() {
                let mut x = *sample * self.preamp_lin;
                let state = &mut self.state[ch];
                for (band, coeff) in self.coeffs.iter().enumerate() {
                    x = state[band].process(x, *coeff);
                }
                *sample = x;
            }
        }
    }

    fn recompute(&mut self) {
        self.preamp_lin = db_to_linear(self.preamp_db);
        for (coeff, (&freq, &gain)) in self
            .coeffs
            .iter_mut()
            .zip(BAND_FREQS_HZ.iter().zip(self.bands_db.iter()))
        {
            *coeff = BiquadCoeffs::peaking(self.sample_rate, freq, BAND_Q, gain);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::linear_to_db;
    use crate::presets::PRESETS;

    fn sine(freq: f32, sample_rate: f32, frames: usize) -> Vec<f32> {
        (0..frames)
            .map(|i| (2.0 * std::f32::consts::PI * freq * i as f32 / sample_rate).sin() * 0.25)
            .collect()
    }

    fn rms(samples: &[f32]) -> f32 {
        let sum: f32 = samples.iter().map(|s| s * s).sum();
        (sum / samples.len() as f32).sqrt()
    }

    fn settle_and_measure(eq: &mut Equalizer, freq: f32) -> f32 {
        let sr = eq.sample_rate();
        let mut buf = sine(freq, sr, 8_192);
        eq.reset_state();
        eq.process_interleaved(&mut buf);
        // Skip the filter transient.
        rms(&buf[4_096..])
    }

    #[test]
    fn rejects_invalid_construction() {
        assert_eq!(
            Equalizer::new(0.0, 2).unwrap_err(),
            EqError::InvalidSampleRate
        );
        assert_eq!(
            Equalizer::new(44_100.0, 0).unwrap_err(),
            EqError::InvalidChannelCount
        );
    }

    #[test]
    fn flat_eq_is_near_unity() {
        let mut eq = Equalizer::new(44_100.0, 1).unwrap();
        let dry = rms(&sine(1_000.0, 44_100.0, 4_096));
        let wet = settle_and_measure(&mut eq, 1_000.0);
        let delta_db = linear_to_db(wet / dry).abs();
        assert!(delta_db < 0.15, "flat EQ drifted {delta_db} dB");
    }

    #[test]
    fn disabled_eq_is_identity() {
        let mut eq = Equalizer::new(44_100.0, 1).unwrap();
        eq.set_band_db(4, 12.0).unwrap();
        eq.set_enabled(false);
        let mut buf = sine(1_000.0, 44_100.0, 512);
        let original = buf.clone();
        eq.process_interleaved(&mut buf);
        assert_eq!(buf, original);
    }

    #[test]
    fn boost_at_center_frequency_raises_level() {
        let mut eq = Equalizer::new(48_000.0, 1).unwrap();
        eq.set_band_db(4, 12.0).unwrap(); // 1 kHz
        let dry = rms(&sine(1_000.0, 48_000.0, 4_096));
        let wet = settle_and_measure(&mut eq, 1_000.0);
        let gain_db = linear_to_db(wet / dry);
        assert!(
            gain_db > 9.0 && gain_db < 13.5,
            "expected ~12 dB boost at 1 kHz, got {gain_db}"
        );
    }

    #[test]
    fn cut_at_center_frequency_lowers_level() {
        let mut eq = Equalizer::new(48_000.0, 1).unwrap();
        eq.set_band_db(4, -12.0).unwrap();
        let dry = rms(&sine(1_000.0, 48_000.0, 4_096));
        let wet = settle_and_measure(&mut eq, 1_000.0);
        let gain_db = linear_to_db(wet / dry);
        assert!(
            gain_db < -9.0 && gain_db > -13.5,
            "expected ~-12 dB cut at 1 kHz, got {gain_db}"
        );
    }

    #[test]
    fn off_band_sine_is_mostly_unaffected_by_distant_slider() {
        let mut eq = Equalizer::new(48_000.0, 1).unwrap();
        eq.set_band_db(0, 12.0).unwrap(); // 60 Hz
        let dry = rms(&sine(6_000.0, 48_000.0, 4_096));
        let wet = settle_and_measure(&mut eq, 6_000.0);
        let gain_db = linear_to_db(wet / dry).abs();
        assert!(gain_db < 1.5, "60 Hz slider leaked {gain_db} dB into 6 kHz");
    }

    #[test]
    fn preamp_scales_without_bands() {
        let mut eq = Equalizer::new(44_100.0, 1).unwrap();
        eq.set_preamp_db(6.0);
        let dry = rms(&sine(440.0, 44_100.0, 2_048));
        let wet = settle_and_measure(&mut eq, 440.0);
        let gain_db = linear_to_db(wet / dry);
        assert!((gain_db - 6.0).abs() < 0.2, "preamp produced {gain_db} dB");
    }

    #[test]
    fn clamps_gains_and_rejects_bad_band() {
        let mut eq = Equalizer::new(44_100.0, 2).unwrap();
        eq.set_preamp_db(40.0);
        assert_eq!(eq.preamp_db(), GAIN_MAX_DB);
        eq.set_band_db(0, -40.0).unwrap();
        assert_eq!(eq.band_db(0).unwrap(), GAIN_MIN_DB);
        assert_eq!(
            eq.set_band_db(99, 0.0).unwrap_err(),
            EqError::InvalidBand(99)
        );
    }

    #[test]
    fn stereo_channels_are_independent() {
        let mut eq = Equalizer::new(44_100.0, 2).unwrap();
        eq.set_band_db(4, 12.0).unwrap();
        let mut buf = vec![0.0; 2_048];
        for i in 0..1_024 {
            let s = (2.0 * std::f32::consts::PI * 1_000.0 * i as f32 / 44_100.0).sin() * 0.2;
            buf[i * 2] = s;
            buf[i * 2 + 1] = 0.0;
        }
        eq.process_interleaved(&mut buf);
        let right_energy: f32 = buf.iter().skip(1).step_by(2).map(|s| s.abs()).sum();
        assert!(
            right_energy < 1.0e-4,
            "silent channel leaked {right_energy}"
        );
    }

    #[test]
    fn presets_are_named_and_in_range() {
        assert!(PRESETS.len() >= 8);
        let mut eq = Equalizer::new(44_100.0, 2).unwrap();
        for preset in PRESETS {
            eq.apply_preset(preset);
            assert!((GAIN_MIN_DB..=GAIN_MAX_DB).contains(&eq.preamp_db()));
            for g in eq.bands_db() {
                assert!((GAIN_MIN_DB..=GAIN_MAX_DB).contains(&g));
            }
        }
        let rock = PRESETS.iter().find(|p| p.name == "Rock").unwrap();
        eq.apply_preset(rock);
        assert_eq!(eq.bands_db(), rock.bands_db);
    }

    #[test]
    fn reconfigure_preserves_sliders() {
        let mut eq = Equalizer::new(44_100.0, 2).unwrap();
        eq.set_band_db(2, 4.5).unwrap();
        eq.reconfigure(48_000.0, 1).unwrap();
        assert_eq!(eq.sample_rate(), 48_000.0);
        assert_eq!(eq.channels(), 1);
        assert_eq!(eq.band_db(2).unwrap(), 4.5);
    }
}
