//! m3u / m3u8 / pls readers and writers.

use crate::queue::{resolve_entry, Playlist, Track};
use crate::{format_from_path, PlaylistFormat};
use std::fs;
use std::path::{Path, PathBuf};

/// Playlist parse or I/O failure.
#[derive(Debug, thiserror::Error)]
pub enum PlaylistParseError {
    /// File could not be read.
    #[error("failed to read playlist: {0}")]
    Io(#[from] std::io::Error),
    /// Extension is not a supported playlist type.
    #[error("unsupported playlist format")]
    UnsupportedFormat,
    /// File contents were not valid for the declared format.
    #[error("invalid playlist: {0}")]
    Invalid(String),
}

/// Load a playlist from disk, resolving relative paths against the file's directory.
pub fn load_playlist_file(path: &Path) -> Result<Playlist, PlaylistParseError> {
    let format = format_from_path(path).ok_or(PlaylistParseError::UnsupportedFormat)?;
    let bytes = fs::read(path)?;
    let text = decode_playlist_bytes(&bytes, format);
    let mut tracks = match format {
        PlaylistFormat::M3u | PlaylistFormat::M3u8 => parse_m3u(&text)?,
        PlaylistFormat::Pls => parse_pls(&text)?,
    };
    for track in &mut tracks {
        track.path = resolve_entry(path, &track.path);
    }
    Ok(Playlist::from_tracks(tracks))
}

/// Parse m3u or m3u8 text into tracks. Paths are left as written.
pub fn parse_m3u(text: &str) -> Result<Vec<Track>, PlaylistParseError> {
    let mut tracks = Vec::new();
    let mut pending_title: Option<String> = None;
    let mut pending_duration: Option<f64> = None;

    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() {
            continue;
        }
        if let Some(rest) = line.strip_prefix("#EXTINF:") {
            let (dur, title) = parse_extinf(rest);
            pending_duration = dur;
            pending_title = title;
            continue;
        }
        if line.starts_with('#') {
            continue;
        }
        tracks.push(Track {
            path: PathBuf::from(line),
            title: pending_title.take(),
            duration_secs: pending_duration.take(),
        });
    }
    Ok(tracks)
}

/// Parse PLS text into tracks. Paths are left as written.
pub fn parse_pls(text: &str) -> Result<Vec<Track>, PlaylistParseError> {
    let mut files: Vec<(u32, PathBuf)> = Vec::new();
    let mut titles: Vec<(u32, String)> = Vec::new();
    let mut lengths: Vec<(u32, Option<f64>)> = Vec::new();
    let mut saw_header = false;

    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with(';') {
            continue;
        }
        if line.eq_ignore_ascii_case("[playlist]") {
            saw_header = true;
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        let key = key.trim();
        let value = value.trim();
        if let Some(n) = numbered_key(key, "File") {
            files.push((n, PathBuf::from(value)));
        } else if let Some(n) = numbered_key(key, "Title") {
            titles.push((n, value.to_string()));
        } else if let Some(n) = numbered_key(key, "Length") {
            lengths.push((n, parse_length(value)));
        }
    }

    if !saw_header && files.is_empty() {
        return Err(PlaylistParseError::Invalid(
            "missing [playlist] header".into(),
        ));
    }

    files.sort_by_key(|(n, _)| *n);
    let mut tracks = Vec::new();
    for (n, path) in files {
        let title = titles.iter().find(|(i, _)| *i == n).map(|(_, t)| t.clone());
        let duration_secs = lengths.iter().find(|(i, _)| *i == n).and_then(|(_, d)| *d);
        tracks.push(Track {
            path,
            title,
            duration_secs,
        });
    }
    Ok(tracks)
}

/// Write an extended m3u. `utf8` selects the `#EXTM3U` flavour used by `.m3u8`.
pub fn write_m3u(tracks: &[Track], utf8: bool) -> String {
    let _ = utf8;
    let mut out = String::from("#EXTM3U\n");
    for track in tracks {
        let duration = track.duration_secs.map(|d| d.round() as i64).unwrap_or(-1);
        let title = track.display_title();
        out.push_str(&format!("#EXTINF:{duration},{title}\n"));
        out.push_str(&track.path.to_string_lossy());
        out.push('\n');
    }
    out
}

/// Write a PLS playlist.
pub fn write_pls(tracks: &[Track]) -> String {
    let mut out = String::from("[playlist]\n");
    for (i, track) in tracks.iter().enumerate() {
        let n = i + 1;
        out.push_str(&format!("File{n}={}\n", track.path.to_string_lossy()));
        out.push_str(&format!("Title{n}={}\n", track.display_title()));
        let length = track.duration_secs.map(|d| d.round() as i64).unwrap_or(-1);
        out.push_str(&format!("Length{n}={length}\n"));
    }
    out.push_str(&format!("NumberOfEntries={}\n", tracks.len()));
    out.push_str("Version=2\n");
    out
}

fn parse_extinf(rest: &str) -> (Option<f64>, Option<String>) {
    let (dur_str, title) = match rest.split_once(',') {
        Some((d, t)) => (
            d.trim(),
            Some(t.trim().to_string()).filter(|s| !s.is_empty()),
        ),
        None => (rest.trim(), None),
    };
    (parse_length(dur_str), title)
}

fn parse_length(value: &str) -> Option<f64> {
    let v: f64 = value.parse().ok()?;
    if v < 0.0 {
        None
    } else {
        Some(v)
    }
}

fn numbered_key(key: &str, prefix: &str) -> Option<u32> {
    if key.len() <= prefix.len() {
        return None;
    }
    if !key[..prefix.len()].eq_ignore_ascii_case(prefix) {
        return None;
    }
    key[prefix.len()..].parse().ok()
}

fn decode_playlist_bytes(bytes: &[u8], format: PlaylistFormat) -> String {
    if format == PlaylistFormat::M3u8 || std::str::from_utf8(bytes).is_ok() {
        String::from_utf8_lossy(bytes).into_owned()
    } else {
        // Classic .m3u files are often Latin-1.
        bytes.iter().map(|&b| b as char).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn parse_extended_m3u() {
        let text = "\
#EXTM3U
#EXTINF:123,Artist - Title
music/song one.flac
# a comment
plain.mp3
#EXTINF:-1,Unknown
stream.ogg
";
        let tracks = parse_m3u(text).unwrap();
        assert_eq!(tracks.len(), 3);
        assert_eq!(tracks[0].path, PathBuf::from("music/song one.flac"));
        assert_eq!(tracks[0].title.as_deref(), Some("Artist - Title"));
        assert_eq!(tracks[0].duration_secs, Some(123.0));
        assert_eq!(tracks[1].path, PathBuf::from("plain.mp3"));
        assert!(tracks[1].title.is_none());
        assert_eq!(tracks[2].duration_secs, None);
    }

    #[test]
    fn parse_pls_out_of_order_keys() {
        let text = "\
[playlist]
File2=b.wav
Title2=Second
Length2=10
File1=a.wav
Title1=First
Length1=-1
NumberOfEntries=2
Version=2
";
        let tracks = parse_pls(text).unwrap();
        assert_eq!(tracks.len(), 2);
        assert_eq!(tracks[0].title.as_deref(), Some("First"));
        assert_eq!(tracks[0].duration_secs, None);
        assert_eq!(tracks[1].path, PathBuf::from("b.wav"));
        assert_eq!(tracks[1].duration_secs, Some(10.0));
    }

    #[test]
    fn pls_without_header_or_files_is_invalid() {
        let err = parse_pls("not a playlist").unwrap_err();
        match err {
            PlaylistParseError::Invalid(_) => {}
            other => panic!("unexpected {other:?}"),
        }
    }

    #[test]
    fn round_trip_m3u_and_pls() {
        let tracks = vec![
            Track {
                path: PathBuf::from("one.flac"),
                title: Some("One".into()),
                duration_secs: Some(9.0),
            },
            Track::from_path("two.mp3"),
        ];
        let m3u = write_m3u(&tracks, true);
        let parsed = parse_m3u(&m3u).unwrap();
        assert_eq!(parsed[0].title.as_deref(), Some("One"));
        assert_eq!(parsed[1].path, PathBuf::from("two.mp3"));

        let pls = write_pls(&tracks);
        let parsed = parse_pls(&pls).unwrap();
        assert_eq!(parsed.len(), 2);
        assert_eq!(parsed[0].duration_secs, Some(9.0));
    }

    #[test]
    fn load_resolves_relative_paths() {
        let dir = std::env::temp_dir().join("ulm-playlist-test");
        let _ = fs::create_dir_all(&dir);
        let path = dir.join("list.m3u8");
        {
            let mut f = fs::File::create(&path).unwrap();
            writeln!(f, "#EXTM3U").unwrap();
            writeln!(f, "track.flac").unwrap();
        }
        let list = load_playlist_file(&path).unwrap();
        assert_eq!(list.tracks()[0].path, dir.join("track.flac"));
        let _ = fs::remove_file(&path);
    }

    #[test]
    fn latin1_m3u_decodes() {
        let mut bytes = b"#EXTM3U\n".to_vec();
        bytes.extend_from_slice(&[b'c', b'a', b'f', 0xE9, b'.', b'm', b'p', b'3', b'\n']);
        let text = decode_playlist_bytes(&bytes, PlaylistFormat::M3u);
        let tracks = parse_m3u(&text).unwrap();
        assert_eq!(tracks[0].path, PathBuf::from("café.mp3"));
    }
}
