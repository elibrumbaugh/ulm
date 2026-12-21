//! Factory EQ presets. Curves are original to Ulm.

use crate::eq::BAND_COUNT;

/// Named equalizer curve.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Preset {
    /// Display name.
    pub name: &'static str,
    /// Preamp in dB.
    pub preamp_db: f32,
    /// Per-band gains in dB, low to high.
    pub bands_db: [f32; BAND_COUNT],
}

/// Built-in presets, including a flat reference.
pub const PRESETS: &[Preset] = &[
    Preset {
        name: "Flat",
        preamp_db: 0.0,
        bands_db: [0.0; BAND_COUNT],
    },
    Preset {
        name: "Rock",
        preamp_db: -1.0,
        bands_db: [4.5, 3.0, 1.5, 0.0, -1.0, 0.5, 2.5, 4.0, 4.5, 4.5],
    },
    Preset {
        name: "Pop",
        preamp_db: -0.5,
        bands_db: [-1.0, 1.5, 3.0, 3.5, 2.5, 0.5, -0.5, -0.5, -0.5, -1.0],
    },
    Preset {
        name: "Jazz",
        preamp_db: 0.0,
        bands_db: [3.0, 2.0, 1.0, 1.5, -1.0, -1.0, 0.0, 1.5, 2.5, 3.0],
    },
    Preset {
        name: "Classical",
        preamp_db: 0.0,
        bands_db: [4.0, 3.0, 2.0, 1.5, -1.0, -1.0, 0.0, 2.0, 3.0, 3.5],
    },
    Preset {
        name: "Bass",
        preamp_db: -2.0,
        bands_db: [6.0, 5.0, 4.0, 2.0, 0.5, 0.0, 0.0, 0.0, 0.0, 0.0],
    },
    Preset {
        name: "Treble",
        preamp_db: -1.5,
        bands_db: [0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 2.5, 4.5, 5.5, 6.0],
    },
    Preset {
        name: "Vocal",
        preamp_db: -0.5,
        bands_db: [-2.0, -1.5, 0.0, 2.0, 3.5, 3.5, 2.0, 0.5, 0.0, -1.0],
    },
    Preset {
        name: "Electronic",
        preamp_db: -1.0,
        bands_db: [4.0, 3.5, 1.0, 0.0, -1.5, 1.5, 0.5, 2.0, 3.5, 4.0],
    },
    Preset {
        name: "Acoustic",
        preamp_db: 0.0,
        bands_db: [3.5, 3.0, 2.0, 0.5, 1.0, 1.5, 2.0, 2.5, 2.0, 1.5],
    },
];

/// Look up a preset by case-insensitive name.
pub fn preset_by_name(name: &str) -> Option<&'static Preset> {
    PRESETS
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case(name.trim()))
}
