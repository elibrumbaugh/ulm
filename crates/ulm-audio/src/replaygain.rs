//! ReplayGain tag extraction from Symphonia metadata.

/// Parsed ReplayGain values. Gains are in dB; peaks are linear sample peaks.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct ReplayGain {
    /// Track gain in dB, if tagged.
    pub track_gain_db: Option<f32>,
    /// Album gain in dB, if tagged.
    pub album_gain_db: Option<f32>,
    /// Track peak, if tagged.
    pub track_peak: Option<f32>,
    /// Album peak, if tagged.
    pub album_peak: Option<f32>,
}

impl ReplayGain {
    /// True when any field is present.
    pub fn is_empty(&self) -> bool {
        self.track_gain_db.is_none()
            && self.album_gain_db.is_none()
            && self.track_peak.is_none()
            && self.album_peak.is_none()
    }

    /// Linear multiplier for the chosen mode, falling back across track/album.
    pub fn linear_gain(&self, album: bool) -> f32 {
        let db = if album {
            self.album_gain_db.or(self.track_gain_db)
        } else {
            self.track_gain_db.or(self.album_gain_db)
        };
        db.map(ulm_dsp::db_to_linear).unwrap_or(1.0)
    }
}

/// Read ReplayGain from a decoder's collected tags.
pub fn from_tags(tags: &[(String, String)]) -> ReplayGain {
    let mut rg = ReplayGain::default();
    for (key, value) in tags {
        let key = normalize_key(key);
        match key.as_str() {
            "REPLAYGAIN_TRACK_GAIN" | "REPLAYGAIN TRACK GAIN" => {
                rg.track_gain_db = parse_gain(value);
            }
            "REPLAYGAIN_ALBUM_GAIN" | "REPLAYGAIN ALBUM GAIN" => {
                rg.album_gain_db = parse_gain(value);
            }
            "REPLAYGAIN_TRACK_PEAK" | "REPLAYGAIN TRACK PEAK" => {
                rg.track_peak = parse_peak(value);
            }
            "REPLAYGAIN_ALBUM_PEAK" | "REPLAYGAIN ALBUM PEAK" => {
                rg.album_peak = parse_peak(value);
            }
            _ => {}
        }
    }
    rg
}

fn normalize_key(key: &str) -> String {
    key.trim()
        .trim_start_matches("TXXX:")
        .replace(['-', '.'], "_")
        .to_ascii_uppercase()
}

fn parse_gain(value: &str) -> Option<f32> {
    let trimmed = value
        .trim()
        .trim_end_matches("dB")
        .trim_end_matches("db")
        .trim();
    trimmed.parse().ok()
}

fn parse_peak(value: &str) -> Option<f32> {
    value.trim().parse().ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_common_tag_spellings() {
        let tags = vec![
            ("replaygain_track_gain".into(), "-6.50 dB".into()),
            ("REPLAYGAIN_ALBUM_GAIN".into(), "-5.0".into()),
            ("TXXX:REPLAYGAIN_TRACK_PEAK".into(), "0.988".into()),
        ];
        let rg = from_tags(&tags);
        assert_eq!(rg.track_gain_db, Some(-6.50));
        assert_eq!(rg.album_gain_db, Some(-5.0));
        assert_eq!(rg.track_peak, Some(0.988));
        let linear = rg.linear_gain(false);
        assert!((linear - ulm_dsp::db_to_linear(-6.50)).abs() < 1e-5);
    }
}
