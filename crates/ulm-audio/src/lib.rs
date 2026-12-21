//! Audio core for Ulm: Symphonia decode, optional cpal output, ReplayGain,
//! gapless hand-off, seek, and the DSP chain that feeds the visualizers.

#![deny(missing_docs)]

mod decode;
mod engine;
mod output;
mod replaygain;
mod resample;
mod wav;

pub use decode::{DecodeError, Decoder, TrackInfo};
pub use engine::{Engine, EngineError, PlaybackState, ReplayGainMode};
pub use output::{open_output, AudioOutput, NullOutput, OutputError};
pub use replaygain::ReplayGain;
pub use wav::write_sine_wav;

/// Target mix format used by the engine after decode.
pub const ENGINE_CHANNELS: usize = 2;
