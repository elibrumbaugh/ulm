//! DSP primitives for Ulm: a 10-band graphic equalizer, spectrum analysis,
//! and an oscilloscope tap for compact visualizers.
//!
//! The equalizer uses the classic compact-player band centers
//! (60 Hz … 16 kHz) with independent preamp. Processing is in-place on
//! interleaved `f32` frames so the audio callback can stay allocation-free
//! after construction.

#![deny(missing_docs)]
#![forbid(unsafe_code)]

mod biquad;
mod eq;
mod fft;
mod oscilloscope;
mod presets;
mod spectrum;

pub use eq::{EqError, Equalizer, BAND_COUNT, BAND_FREQS_HZ, GAIN_MAX_DB, GAIN_MIN_DB};
pub use oscilloscope::Oscilloscope;
pub use presets::{preset_by_name, Preset, PRESETS};
pub use spectrum::{SpectrumAnalyzer, SpectrumError};

/// Convert decibels to a linear amplitude multiplier.
#[inline]
pub fn db_to_linear(db: f32) -> f32 {
    10f32.powf(db / 20.0)
}

/// Convert a linear amplitude multiplier to decibels.
#[inline]
pub fn linear_to_db(linear: f32) -> f32 {
    20.0 * linear.max(1.0e-12).log10()
}
