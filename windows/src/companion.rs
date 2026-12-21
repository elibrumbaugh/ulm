//! Now Playing companion state.
//!
//! Local Ulm playback wins while it is playing or paused. When Ulm is idle
//! and follow is enabled, an external SMTC session can own the readout.

use crate::engine::PlayState;

/// Where a mirrored session comes from.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ExternalSource {
    /// Spotify.
    Spotify,
    /// YouTube Music, including browser and PWA sessions.
    YouTubeMusic,
    /// Any other SMTC publisher. The string is the badge.
    Other(String),
}

impl ExternalSource {
    /// Short uppercase badge drawn in the aperture.
    pub fn badge(&self) -> &str {
        match self {
            ExternalSource::Spotify => "SPOTIFY",
            ExternalSource::YouTubeMusic => "YOUTUBE MUSIC",
            ExternalSource::Other(name) => name.as_str(),
        }
    }
}

/// One mirrored track.
#[derive(Clone, Debug, PartialEq)]
pub struct ExternalTrack {
    /// Publisher.
    pub source: ExternalSource,
    /// Track title.
    pub title: String,
    /// Artist. Empty when the session has none.
    pub artist: String,
    /// Duration in seconds, when the timeline reports one.
    pub duration_secs: Option<f64>,
    /// Position in seconds.
    pub position_secs: Option<f64>,
    /// Session is playing, not merely paused or stopped.
    pub playing: bool,
}

impl ExternalTrack {
    /// `SPOTIFY · Artist`, or just the badge when the artist is empty.
    pub fn source_line(&self) -> String {
        let artist = self.artist.trim();
        if artist.is_empty() {
            self.source.badge().to_string()
        } else {
            format!("{} · {artist}", self.source.badge())
        }
    }
}

/// Who owns the Main readout.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CompanionOwner {
    /// Ulm's own engine.
    Local,
    /// An external session.
    External,
}

/// Local playback always wins while playing or paused.
pub fn companion_owner(
    local: PlayState,
    follow_enabled: bool,
    external: Option<&ExternalTrack>,
) -> CompanionOwner {
    if local == PlayState::Playing || local == PlayState::Paused {
        return CompanionOwner::Local;
    }
    if follow_enabled && external.is_some_and(|track| !track.title.is_empty()) {
        return CompanionOwner::External;
    }
    CompanionOwner::Local
}

/// Classify an SMTC session from its AppUserModelID and media strings.
pub fn classify_smtc_source(aumid: &str, title: &str, artist: &str, album: &str) -> ExternalSource {
    let id = aumid.to_ascii_lowercase();
    let blob = format!("{aumid}\n{title}\n{artist}\n{album}").to_ascii_lowercase();
    if id.contains("spotify") || blob.contains("spotify") {
        return ExternalSource::Spotify;
    }
    let youtube_music = blob.contains("youtube music")
        || id.contains("youtubemusic")
        || id.contains("youtube-music")
        || id.contains("youtube_music");
    if youtube_music {
        return ExternalSource::YouTubeMusic;
    }
    if let Some(browser) = browser_badge(&id) {
        return ExternalSource::Other(browser.to_string());
    }
    let name = friendly_app_name(aumid);
    if name.is_empty() {
        ExternalSource::Other("MEDIA".into())
    } else {
        ExternalSource::Other(name)
    }
}

fn browser_badge(aumid_lower: &str) -> Option<&'static str> {
    if aumid_lower.contains("brave") {
        Some("BRAVE")
    } else if aumid_lower.contains("arc") {
        Some("ARC")
    } else if aumid_lower.contains("msedge") || aumid_lower.contains("edge") {
        Some("EDGE")
    } else if aumid_lower.contains("chrome") {
        Some("CHROME")
    } else {
        None
    }
}

fn friendly_app_name(aumid: &str) -> String {
    let trimmed = aumid.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    let tail = trimmed
        .rsplit(['\\', '/', '.'])
        .find(|part| !part.is_empty())
        .unwrap_or(trimmed);
    let stem = tail.trim_end_matches(".exe").trim_end_matches(".EXE");
    stem.to_ascii_uppercase()
}

/// 100-nanosecond SMTC ticks to seconds.
pub fn ticks_to_secs(ticks: i64) -> f64 {
    ticks as f64 / 10_000_000.0
}

/// Prefer a playing session, then Spotify, then YouTube Music, then anything titled.
pub fn pick_session(candidates: &[ExternalTrack]) -> Option<&ExternalTrack> {
    if candidates.is_empty() {
        return None;
    }
    let mut best: Option<&ExternalTrack> = None;
    for track in candidates {
        if track.title.trim().is_empty() {
            continue;
        }
        best = Some(match best {
            None => track,
            Some(current) => {
                if rank(track) > rank(current) {
                    track
                } else {
                    current
                }
            }
        });
    }
    best
}

fn rank(track: &ExternalTrack) -> u8 {
    let mut score = 0;
    if track.playing {
        score += 4;
    }
    match track.source {
        ExternalSource::Spotify => score += 2,
        ExternalSource::YouTubeMusic => score += 1,
        ExternalSource::Other(_) => {}
    }
    score
}

/// Parse a YouTube Music window or tab title into title and artist.
pub fn parse_youtube_music_title(raw: &str) -> Option<(String, String)> {
    let mut text = raw.trim().to_string();
    if text.is_empty() {
        return None;
    }
    let suffixes = [
        " - YouTube Music",
        " — YouTube Music",
        " | YouTube Music",
        " - youtube music",
    ];
    for suffix in suffixes {
        if text
            .to_ascii_lowercase()
            .ends_with(&suffix.to_ascii_lowercase())
        {
            text = text[..text.len() - suffix.len()].trim().to_string();
        }
    }
    if text.eq_ignore_ascii_case("youtube music") {
        return None;
    }
    for separator in [" - ", " — ", " – ", " | "] {
        if let Some(index) = text.find(separator) {
            let left = text[..index].trim();
            let right = text[index + separator.len()..].trim();
            if !left.is_empty() && !right.is_empty() {
                return Some((left.to_string(), right.to_string()));
            }
        }
    }
    Some((text, String::new()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn spotify() -> ExternalTrack {
        ExternalTrack {
            source: ExternalSource::Spotify,
            title: "Grid".into(),
            artist: "Ulm".into(),
            duration_secs: Some(180.0),
            position_secs: Some(12.0),
            playing: true,
        }
    }

    #[test]
    fn local_playback_preempts_companion() {
        let external = spotify();
        assert_eq!(
            companion_owner(PlayState::Playing, true, Some(&external)),
            CompanionOwner::Local
        );
        assert_eq!(
            companion_owner(PlayState::Paused, true, Some(&external)),
            CompanionOwner::Local
        );
        assert_eq!(
            companion_owner(PlayState::Stopped, true, Some(&external)),
            CompanionOwner::External
        );
        assert_eq!(
            companion_owner(PlayState::Stopped, false, Some(&external)),
            CompanionOwner::Local
        );
        assert_eq!(
            companion_owner(PlayState::Stopped, true, None),
            CompanionOwner::Local
        );
    }

    #[test]
    fn badges_and_browser_sessions() {
        assert_eq!(
            classify_smtc_source("Spotify.exe", "Grid", "Ulm", ""),
            ExternalSource::Spotify
        );
        assert_eq!(
            classify_smtc_source("Chrome", "study-no-4", "Ulm", "YouTube Music"),
            ExternalSource::YouTubeMusic
        );
        assert_eq!(
            classify_smtc_source("MSEdge", "Hour", "Ulm", "Album"),
            ExternalSource::Other("EDGE".into())
        );
        assert_eq!(
            classify_smtc_source("Brave.YouTubeMusic", "Hour", "", ""),
            ExternalSource::YouTubeMusic
        );
        assert_eq!(
            classify_smtc_source("Arc.exe", "Hour", "", ""),
            ExternalSource::Other("ARC".into())
        );
        assert_eq!(spotify().source_line(), "SPOTIFY · Ulm");
    }

    #[test]
    fn pick_prefers_playing_spotify() {
        let paused = ExternalTrack {
            playing: false,
            ..spotify()
        };
        let chrome = ExternalTrack {
            source: ExternalSource::Other("CHROME".into()),
            title: "Tab".into(),
            artist: String::new(),
            duration_secs: None,
            position_secs: None,
            playing: true,
        };
        let playing = spotify();
        let candidates = [paused, chrome, playing.clone()];
        let picked = pick_session(&candidates).unwrap();
        assert_eq!(picked, &playing);
    }

    #[test]
    fn youtube_title_and_ticks() {
        let parsed = parse_youtube_music_title("Warm Grey - Ulm - YouTube Music").unwrap();
        assert_eq!(parsed.0, "Warm Grey");
        assert_eq!(parsed.1, "Ulm");
        assert!(parse_youtube_music_title("YouTube Music").is_none());
        assert!((ticks_to_secs(25_000_000) - 2.5).abs() < 0.0001);
    }
}
