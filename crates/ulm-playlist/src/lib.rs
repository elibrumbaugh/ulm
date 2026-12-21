//! Playlist model for Ulm: load and save m3u, m3u8, and pls, then walk the
//! list with shuffle and repeat.

#![deny(missing_docs)]
#![forbid(unsafe_code)]

mod parse;
mod queue;

pub use parse::{
    load_playlist_file, parse_m3u, parse_pls, write_m3u, write_pls, PlaylistParseError,
};
pub use queue::{Playlist, RepeatMode, Track};

use std::path::Path;

/// Guess a playlist format from a path extension.
pub fn format_from_path(path: &Path) -> Option<PlaylistFormat> {
    let ext = path.extension()?.to_str()?.to_ascii_lowercase();
    match ext.as_str() {
        "m3u" => Some(PlaylistFormat::M3u),
        "m3u8" => Some(PlaylistFormat::M3u8),
        "pls" => Some(PlaylistFormat::Pls),
        _ => None,
    }
}

/// On-disk playlist formats Ulm reads and writes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlaylistFormat {
    /// Extended M3U, typically Latin-1 or locale encoding.
    M3u,
    /// UTF-8 M3U.
    M3u8,
    /// PLS INI-style playlist.
    Pls,
}
