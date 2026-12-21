//! In-memory playlist with shuffle and repeat.

use std::path::{Path, PathBuf};

/// Repeat behaviour after the current track ends.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum RepeatMode {
    /// Stop after the last track.
    #[default]
    Off,
    /// Repeat the current track.
    One,
    /// Loop the whole list.
    All,
}

/// One playlist entry.
#[derive(Clone, Debug, PartialEq)]
pub struct Track {
    /// Filesystem path or URL string as stored in the playlist.
    pub path: PathBuf,
    /// Optional display title.
    pub title: Option<String>,
    /// Optional duration in seconds. `-1` in files becomes `None`.
    pub duration_secs: Option<f64>,
}

impl Track {
    /// Track from a path with no metadata.
    pub fn from_path(path: impl Into<PathBuf>) -> Self {
        Self {
            path: path.into(),
            title: None,
            duration_secs: None,
        }
    }

    /// Title if present, otherwise the file stem or full path.
    pub fn display_title(&self) -> String {
        if let Some(title) = &self.title {
            if !title.is_empty() {
                return title.clone();
            }
        }
        self.path
            .file_stem()
            .and_then(|s| s.to_str())
            .map(|s| s.to_string())
            .unwrap_or_else(|| self.path.to_string_lossy().into_owned())
    }
}

/// Ordered list of tracks plus playback cursor, shuffle, and repeat.
#[derive(Clone, Debug)]
pub struct Playlist {
    tracks: Vec<Track>,
    /// Playback order as indices into `tracks`. Identity when shuffle is off.
    order: Vec<usize>,
    /// Index into `order`, if anything is selected.
    cursor: Option<usize>,
    shuffle: bool,
    repeat: RepeatMode,
    rng: u64,
}

impl Default for Playlist {
    fn default() -> Self {
        Self::new()
    }
}

impl Playlist {
    /// Empty playlist.
    pub fn new() -> Self {
        Self {
            tracks: Vec::new(),
            order: Vec::new(),
            cursor: None,
            shuffle: false,
            repeat: RepeatMode::Off,
            rng: 0x9E37_79B9_7F4A_7C15,
        }
    }

    /// Build from tracks, selecting the first if any.
    pub fn from_tracks(tracks: Vec<Track>) -> Self {
        let mut list = Self::new();
        list.tracks = tracks;
        list.rebuild_order();
        if !list.tracks.is_empty() {
            list.cursor = Some(0);
        }
        list
    }

    /// Seed the shuffle RNG. Useful for deterministic tests.
    pub fn seed_shuffle(&mut self, seed: u64) {
        self.rng = seed | 1;
        if self.shuffle {
            self.rebuild_order();
        }
    }

    /// Number of tracks.
    pub fn len(&self) -> usize {
        self.tracks.len()
    }

    /// Whether the list is empty.
    pub fn is_empty(&self) -> bool {
        self.tracks.is_empty()
    }

    /// Borrow all tracks in file order.
    pub fn tracks(&self) -> &[Track] {
        &self.tracks
    }

    /// Append a track. Selects it if the list was empty.
    pub fn push(&mut self, track: Track) {
        self.tracks.push(track);
        self.rebuild_order();
        if self.cursor.is_none() {
            self.cursor = Some(0);
        }
    }

    /// Remove a track by file-order index.
    pub fn remove(&mut self, index: usize) -> Option<Track> {
        if index >= self.tracks.len() {
            return None;
        }
        let current_track = self.current_index();
        let track = self.tracks.remove(index);
        self.rebuild_order();
        self.cursor = match current_track {
            Some(_) if self.tracks.is_empty() => None,
            Some(cur) if cur == index => Some(self.order_pos_of(index.min(self.tracks.len() - 1))),
            Some(cur) if cur > index => Some(self.order_pos_of(cur - 1)),
            Some(cur) => Some(self.order_pos_of(cur)),
            None => None,
        };
        Some(track)
    }

    /// Clear every track.
    pub fn clear(&mut self) {
        self.tracks.clear();
        self.order.clear();
        self.cursor = None;
    }

    /// Currently selected track.
    pub fn current(&self) -> Option<&Track> {
        self.current_index().map(|i| &self.tracks[i])
    }

    /// File-order index of the current track.
    pub fn current_index(&self) -> Option<usize> {
        self.cursor.map(|c| self.order[c])
    }

    /// Select a track by file-order index.
    pub fn select(&mut self, index: usize) -> bool {
        if index >= self.tracks.len() {
            return false;
        }
        self.cursor = Some(self.order_pos_of(index));
        true
    }

    /// Whether shuffle is on.
    pub fn shuffle(&self) -> bool {
        self.shuffle
    }

    /// Enable or disable shuffle. Turning shuffle on rebuilds a random order
    /// that keeps the current track in place.
    pub fn set_shuffle(&mut self, shuffle: bool) {
        if self.shuffle == shuffle {
            return;
        }
        let current = self.current_index();
        self.shuffle = shuffle;
        self.rebuild_order();
        if let Some(idx) = current {
            self.cursor = Some(self.order_pos_of(idx));
        }
    }

    /// Current repeat mode.
    pub fn repeat(&self) -> RepeatMode {
        self.repeat
    }

    /// Set repeat mode.
    pub fn set_repeat(&mut self, repeat: RepeatMode) {
        self.repeat = repeat;
    }

    /// Cycle Off → All → One → Off, matching a compact hardware-style toggle.
    pub fn cycle_repeat(&mut self) -> RepeatMode {
        self.repeat = match self.repeat {
            RepeatMode::Off => RepeatMode::All,
            RepeatMode::All => RepeatMode::One,
            RepeatMode::One => RepeatMode::Off,
        };
        self.repeat
    }

    /// Advance after a track finishes, honouring repeat.
    pub fn advance_auto(&mut self) -> Option<&Track> {
        match self.repeat {
            RepeatMode::One => self.current(),
            RepeatMode::All | RepeatMode::Off => self.step(1, self.repeat == RepeatMode::All),
        }
    }

    /// User pressed next. Repeat-one still moves, matching typical players.
    #[allow(clippy::should_implement_trait)]
    pub fn next(&mut self) -> Option<&Track> {
        let wrap = self.repeat != RepeatMode::Off;
        self.step(1, wrap)
    }

    /// User pressed previous. Wraps when repeat is not Off.
    pub fn previous(&mut self) -> Option<&Track> {
        let wrap = self.repeat != RepeatMode::Off;
        self.step(-1, wrap)
    }

    /// Peek at the upcoming track without moving the cursor, honouring auto-advance rules.
    pub fn peek_next_auto(&self) -> Option<&Track> {
        if self.tracks.is_empty() {
            return None;
        }
        match self.repeat {
            RepeatMode::One => self.current(),
            RepeatMode::All => {
                let cursor = self.cursor.unwrap_or(0);
                let next = (cursor + 1) % self.order.len();
                Some(&self.tracks[self.order[next]])
            }
            RepeatMode::Off => {
                let cursor = self.cursor.unwrap_or(0);
                if cursor + 1 < self.order.len() {
                    Some(&self.tracks[self.order[cursor + 1]])
                } else {
                    None
                }
            }
        }
    }

    fn step(&mut self, delta: isize, wrap: bool) -> Option<&Track> {
        if self.order.is_empty() {
            self.cursor = None;
            return None;
        }
        let len = self.order.len() as isize;
        let cursor = self.cursor.unwrap_or(0) as isize;
        let mut next = cursor + delta;
        if wrap {
            next = next.rem_euclid(len);
        } else if next < 0 || next >= len {
            return None;
        }
        self.cursor = Some(next as usize);
        self.current()
    }

    fn rebuild_order(&mut self) {
        self.order = (0..self.tracks.len()).collect();
        if self.shuffle && self.order.len() > 1 {
            self.fisher_yates();
        }
        if let Some(c) = self.cursor {
            if c >= self.order.len() {
                self.cursor = if self.order.is_empty() {
                    None
                } else {
                    Some(self.order.len() - 1)
                };
            }
        }
    }

    fn fisher_yates(&mut self) {
        for i in (1..self.order.len()).rev() {
            let j = (self.next_u64() as usize) % (i + 1);
            self.order.swap(i, j);
        }
    }

    fn next_u64(&mut self) -> u64 {
        // xorshift64*
        let mut x = self.rng;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.rng = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn order_pos_of(&self, track_index: usize) -> usize {
        self.order
            .iter()
            .position(|&i| i == track_index)
            .unwrap_or(0)
    }
}

/// Resolve a playlist entry against the playlist file's directory.
pub fn resolve_entry(playlist_path: &Path, entry: &Path) -> PathBuf {
    if entry.is_absolute() {
        entry.to_path_buf()
    } else {
        playlist_path
            .parent()
            .unwrap_or_else(|| Path::new("."))
            .join(entry)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_list() -> Playlist {
        Playlist::from_tracks(vec![
            Track::from_path("a.flac"),
            Track::from_path("b.flac"),
            Track::from_path("c.flac"),
        ])
    }

    #[test]
    fn starts_on_first_track() {
        let list = sample_list();
        assert_eq!(list.current().unwrap().path, PathBuf::from("a.flac"));
        assert_eq!(list.current_index(), Some(0));
    }

    #[test]
    fn next_stops_at_end_when_repeat_off() {
        let mut list = sample_list();
        assert_eq!(list.next().unwrap().path, PathBuf::from("b.flac"));
        assert_eq!(list.next().unwrap().path, PathBuf::from("c.flac"));
        assert!(list.next().is_none());
        assert_eq!(list.current().unwrap().path, PathBuf::from("c.flac"));
    }

    #[test]
    fn repeat_all_wraps() {
        let mut list = sample_list();
        list.set_repeat(RepeatMode::All);
        list.select(2);
        assert_eq!(list.next().unwrap().path, PathBuf::from("a.flac"));
        assert_eq!(list.previous().unwrap().path, PathBuf::from("c.flac"));
    }

    #[test]
    fn repeat_one_holds_on_auto_advance_but_next_moves() {
        let mut list = sample_list();
        list.set_repeat(RepeatMode::One);
        assert_eq!(list.advance_auto().unwrap().path, PathBuf::from("a.flac"));
        assert_eq!(list.next().unwrap().path, PathBuf::from("b.flac"));
    }

    #[test]
    fn shuffle_is_a_permutation_and_keeps_current() {
        let mut list = sample_list();
        list.seed_shuffle(42);
        list.select(1);
        list.set_shuffle(true);
        assert_eq!(list.current_index(), Some(1));
        let mut seen = Vec::new();
        seen.push(list.current_index().unwrap());
        list.set_repeat(RepeatMode::All);
        for _ in 0..2 {
            list.next();
            seen.push(list.current_index().unwrap());
        }
        seen.sort();
        assert_eq!(seen, vec![0, 1, 2]);
    }

    #[test]
    fn cycle_repeat_order() {
        let mut list = Playlist::new();
        assert_eq!(list.cycle_repeat(), RepeatMode::All);
        assert_eq!(list.cycle_repeat(), RepeatMode::One);
        assert_eq!(list.cycle_repeat(), RepeatMode::Off);
    }

    #[test]
    fn peek_next_auto_respects_repeat() {
        let mut list = sample_list();
        list.select(2);
        assert!(list.peek_next_auto().is_none());
        list.set_repeat(RepeatMode::All);
        assert_eq!(list.peek_next_auto().unwrap().path, PathBuf::from("a.flac"));
        list.set_repeat(RepeatMode::One);
        assert_eq!(list.peek_next_auto().unwrap().path, PathBuf::from("c.flac"));
    }
}
