//! Safe wrapper around the `ulm-ffi` C ABI.
//!
//! The engine is used from the UI thread. Creating it links `ulm-ffi` into
//! `Ulm.exe`.

use std::ffi::{CStr, CString};
use std::os::raw::c_char;

use ulm_ffi::{
    ulm_engine_apply_preset, ulm_engine_artist, ulm_engine_create, ulm_engine_create_headless,
    ulm_engine_cycle_repeat, ulm_engine_destroy, ulm_engine_device_active,
    ulm_engine_duration_secs, ulm_engine_eq_band, ulm_engine_eq_enabled, ulm_engine_gapless,
    ulm_engine_last_error, ulm_engine_load_file, ulm_engine_load_playlist, ulm_engine_next,
    ulm_engine_oscilloscope, ulm_engine_path, ulm_engine_pause, ulm_engine_play,
    ulm_engine_playlist_add, ulm_engine_playlist_clear, ulm_engine_playlist_current,
    ulm_engine_playlist_duration, ulm_engine_playlist_len, ulm_engine_playlist_play_index,
    ulm_engine_playlist_remove, ulm_engine_playlist_title, ulm_engine_position_secs,
    ulm_engine_preamp_db, ulm_engine_previous, ulm_engine_repeat, ulm_engine_replaygain,
    ulm_engine_sample_rate, ulm_engine_seek_secs, ulm_engine_set_eq_band,
    ulm_engine_set_eq_enabled, ulm_engine_set_gapless, ulm_engine_set_preamp_db,
    ulm_engine_set_repeat, ulm_engine_set_replaygain, ulm_engine_set_shuffle,
    ulm_engine_set_volume, ulm_engine_shuffle, ulm_engine_spectrum, ulm_engine_state,
    ulm_engine_stop, ulm_engine_title, ulm_engine_track_channels, ulm_engine_track_sample_rate,
    ulm_engine_volume, UlmEngine, UlmPlaybackState, UlmRepeatMode, UlmReplayGainMode, UlmStatus,
};

/// Transport state.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlayState {
    /// Stopped.
    Stopped,
    /// Playing.
    Playing,
    /// Paused.
    Paused,
}

/// Repeat mode.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RepeatMode {
    /// Stop at the end.
    Off,
    /// Repeat the track.
    One,
    /// Repeat the queue.
    All,
}

/// One playlist row.
#[derive(Clone, Debug, PartialEq)]
pub struct PlaylistRow {
    /// Display title.
    pub title: String,
    /// Duration in seconds, when known.
    pub duration_secs: Option<f64>,
}

/// Owned engine handle.
pub struct Engine {
    raw: *mut UlmEngine,
}

impl Default for Engine {
    fn default() -> Self {
        Self::new()
    }
}

impl Engine {
    /// Try the default device, then a silent sink.
    pub fn new() -> Self {
        Self {
            raw: ulm_engine_create(),
        }
    }

    /// Never open an audio device.
    pub fn headless() -> Self {
        Self {
            raw: ulm_engine_create_headless(),
        }
    }

    /// Whether the handle was created.
    pub fn is_alive(&self) -> bool {
        !self.raw.is_null()
    }

    /// Last error, if any.
    pub fn last_error(&self) -> String {
        if self.raw.is_null() {
            return "engine was not created".into();
        }
        unsafe {
            let ptr = ulm_engine_last_error(self.raw);
            if ptr.is_null() {
                String::new()
            } else {
                CStr::from_ptr(ptr).to_string_lossy().into_owned()
            }
        }
    }

    /// Load one audio file.
    pub fn load_file(&mut self, path: &str) -> bool {
        let path = cstr(path);
        self.ok(unsafe { ulm_engine_load_file(self.raw, path.as_ptr()) })
    }

    /// Load an m3u, m3u8, or pls playlist.
    pub fn load_playlist(&mut self, path: &str) -> bool {
        let path = cstr(path);
        self.ok(unsafe { ulm_engine_load_playlist(self.raw, path.as_ptr()) })
    }

    /// Start playback.
    pub fn play(&mut self) {
        unsafe { ulm_engine_play(self.raw) };
    }

    /// Pause.
    pub fn pause(&mut self) {
        unsafe { ulm_engine_pause(self.raw) };
    }

    /// Stop and rewind.
    pub fn stop(&mut self) {
        unsafe { ulm_engine_stop(self.raw) };
    }

    /// Seek within the current track.
    pub fn seek(&mut self, seconds: f64) {
        unsafe { ulm_engine_seek_secs(self.raw, seconds) };
    }

    /// Next track.
    pub fn next(&mut self) {
        unsafe { ulm_engine_next(self.raw) };
    }

    /// Previous track.
    pub fn previous(&mut self) {
        unsafe { ulm_engine_previous(self.raw) };
    }

    /// Transport state.
    pub fn state(&self) -> PlayState {
        match unsafe { ulm_engine_state(self.raw) } {
            UlmPlaybackState::UlmPlaybackPlaying => PlayState::Playing,
            UlmPlaybackState::UlmPlaybackPaused => PlayState::Paused,
            _ => PlayState::Stopped,
        }
    }

    /// Position in seconds.
    pub fn position(&self) -> f64 {
        unsafe { ulm_engine_position_secs(self.raw) }
    }

    /// Duration in seconds, if known.
    pub fn duration(&self) -> Option<f64> {
        let value = unsafe { ulm_engine_duration_secs(self.raw) };
        if value > 0.0 {
            Some(value)
        } else {
            None
        }
    }

    /// Linear volume, 0 to 1.
    pub fn volume(&self) -> f32 {
        unsafe { ulm_engine_volume(self.raw) }
    }

    /// Set linear volume.
    pub fn set_volume(&mut self, volume: f32) {
        unsafe { ulm_engine_set_volume(self.raw, volume.clamp(0.0, 1.0)) };
    }

    /// Whether shuffle is on.
    pub fn shuffle(&self) -> bool {
        unsafe { ulm_engine_shuffle(self.raw) }
    }

    /// Set shuffle.
    pub fn set_shuffle(&mut self, shuffle: bool) {
        unsafe { ulm_engine_set_shuffle(self.raw, shuffle) };
    }

    /// Repeat mode.
    pub fn repeat_mode(&self) -> RepeatMode {
        match unsafe { ulm_engine_repeat(self.raw) } {
            UlmRepeatMode::UlmRepeatOne => RepeatMode::One,
            UlmRepeatMode::UlmRepeatAll => RepeatMode::All,
            _ => RepeatMode::Off,
        }
    }

    /// Set repeat mode.
    pub fn set_repeat(&mut self, mode: RepeatMode) {
        let raw = match mode {
            RepeatMode::Off => UlmRepeatMode::UlmRepeatOff,
            RepeatMode::One => UlmRepeatMode::UlmRepeatOne,
            RepeatMode::All => UlmRepeatMode::UlmRepeatAll,
        };
        unsafe { ulm_engine_set_repeat(self.raw, raw) };
    }

    /// Cycle Off → All → One.
    pub fn cycle_repeat(&mut self) -> RepeatMode {
        match unsafe { ulm_engine_cycle_repeat(self.raw) } {
            UlmRepeatMode::UlmRepeatOne => RepeatMode::One,
            UlmRepeatMode::UlmRepeatAll => RepeatMode::All,
            _ => RepeatMode::Off,
        }
    }

    /// ReplayGain mode: 0 off, 1 track, 2 album.
    pub fn replay_gain(&self) -> i32 {
        unsafe { ulm_engine_replaygain(self.raw) as i32 }
    }

    /// Set ReplayGain mode.
    pub fn set_replay_gain(&mut self, mode: i32) {
        let raw = match mode {
            1 => UlmReplayGainMode::UlmReplayGainTrack,
            2 => UlmReplayGainMode::UlmReplayGainAlbum,
            _ => UlmReplayGainMode::UlmReplayGainOff,
        };
        unsafe { ulm_engine_set_replaygain(self.raw, raw) };
    }

    /// Gapless hand-off.
    pub fn gapless(&self) -> bool {
        unsafe { ulm_engine_gapless(self.raw) }
    }

    /// Set gapless hand-off.
    pub fn set_gapless(&mut self, enabled: bool) {
        unsafe { ulm_engine_set_gapless(self.raw, enabled) };
    }

    /// Equalizer enabled.
    pub fn eq_enabled(&self) -> bool {
        unsafe { ulm_engine_eq_enabled(self.raw) }
    }

    /// Enable the equalizer.
    pub fn set_eq_enabled(&mut self, enabled: bool) {
        unsafe { ulm_engine_set_eq_enabled(self.raw, enabled) };
    }

    /// Preamp in dB.
    pub fn preamp_db(&self) -> f32 {
        unsafe { ulm_engine_preamp_db(self.raw) }
    }

    /// Set preamp in dB.
    pub fn set_preamp_db(&mut self, db: f32) {
        unsafe { ulm_engine_set_preamp_db(self.raw, db) };
    }

    /// One band in dB.
    pub fn eq_band(&self, band: u32) -> f32 {
        unsafe { ulm_engine_eq_band(self.raw, band) }
    }

    /// Set one band in dB.
    pub fn set_eq_band(&mut self, band: u32, db: f32) {
        unsafe { ulm_engine_set_eq_band(self.raw, band, db) };
    }

    /// Apply a factory preset by name.
    pub fn apply_preset(&mut self, name: &str) -> bool {
        let c = CString::new(name).unwrap_or_else(|_| CString::new("Flat").expect("flat"));
        self.ok(unsafe { ulm_engine_apply_preset(self.raw, c.as_ptr()) })
    }

    /// Spectrum magnitudes.
    pub fn spectrum(&mut self, bands: usize) -> Vec<f32> {
        let mut out = vec![0.0; bands];
        let n = unsafe { ulm_engine_spectrum(self.raw, out.as_mut_ptr(), bands) };
        out.truncate(n);
        out
    }

    /// Oscilloscope samples in -1..=1.
    pub fn oscilloscope(&mut self, count: usize) -> Vec<f32> {
        let mut out = vec![0.0; count];
        let n = unsafe { ulm_engine_oscilloscope(self.raw, out.as_mut_ptr(), count) };
        out.truncate(n);
        out
    }

    /// Current title.
    pub fn title(&self) -> String {
        read_string(|buf, cap| unsafe { ulm_engine_title(self.raw, buf, cap) })
    }

    /// Current artist tag.
    pub fn artist(&self) -> String {
        read_string(|buf, cap| unsafe { ulm_engine_artist(self.raw, buf, cap) })
    }

    /// Codec and rate line for the aperture, or a quiet idle line.
    pub fn source_line(&self) -> String {
        let path = read_string(|buf, cap| unsafe { ulm_engine_path(self.raw, buf, cap) });
        if path.is_empty() {
            return "LOCAL".into();
        }
        let ext = std::path::Path::new(&path)
            .extension()
            .and_then(|ext| ext.to_str())
            .unwrap_or("audio")
            .to_ascii_uppercase();
        let rate = unsafe { ulm_engine_track_sample_rate(self.raw) };
        let channels = unsafe { ulm_engine_track_channels(self.raw) };
        let khz = if rate > 0 {
            format!("{:.1} kHz", rate as f64 / 1000.0)
        } else {
            "— kHz".into()
        };
        let ch = if channels == 1 { "MONO" } else { "STEREO" };
        format!("{ext} · {khz} · {ch}")
    }

    /// Queue length.
    pub fn playlist_len(&self) -> usize {
        unsafe { ulm_engine_playlist_len(self.raw) }
    }

    /// Current queue index.
    pub fn playlist_current(&self) -> Option<usize> {
        let index = unsafe { ulm_engine_playlist_current(self.raw) };
        if index < 0 {
            None
        } else {
            Some(index as usize)
        }
    }

    /// Queue rows for the playlist window.
    pub fn playlist_rows(&self) -> Vec<PlaylistRow> {
        let len = self.playlist_len();
        let mut rows = Vec::with_capacity(len);
        for index in 0..len {
            let title = read_string(|buf, cap| unsafe {
                ulm_engine_playlist_title(self.raw, index, buf, cap)
            });
            let duration = unsafe { ulm_engine_playlist_duration(self.raw, index) };
            rows.push(PlaylistRow {
                title,
                duration_secs: if duration >= 0.0 {
                    Some(duration)
                } else {
                    None
                },
            });
        }
        rows
    }

    /// Append a file or playlist.
    pub fn playlist_add(&mut self, path: &str) -> bool {
        let path = cstr(path);
        self.ok(unsafe { ulm_engine_playlist_add(self.raw, path.as_ptr()) })
    }

    /// Remove a row.
    pub fn playlist_remove(&mut self, index: usize) -> bool {
        self.ok(unsafe { ulm_engine_playlist_remove(self.raw, index) })
    }

    /// Clear the queue.
    pub fn playlist_clear(&mut self) -> bool {
        self.ok(unsafe { ulm_engine_playlist_clear(self.raw) })
    }

    /// Play a row.
    pub fn playlist_play(&mut self, index: usize) -> bool {
        self.ok(unsafe { ulm_engine_playlist_play_index(self.raw, index) })
    }

    /// A real output device is open.
    pub fn device_active(&self) -> bool {
        unsafe { ulm_engine_device_active(self.raw) }
    }

    /// Mix sample rate.
    pub fn sample_rate(&self) -> u32 {
        unsafe { ulm_engine_sample_rate(self.raw) }
    }

    fn ok(&self, status: UlmStatus) -> bool {
        status == UlmStatus::UlmStatusOk
    }
}

impl Drop for Engine {
    fn drop(&mut self) {
        if !self.raw.is_null() {
            unsafe { ulm_engine_destroy(self.raw) };
            self.raw = std::ptr::null_mut();
        }
    }
}

// The UI thread owns the engine. The shell never shares it across threads
// without the window procedure's mutex.
unsafe impl Send for Engine {}

fn cstr(path: &str) -> CString {
    CString::new(path).unwrap_or_else(|_| CString::new("").expect("empty"))
}

fn read_string(read: impl FnOnce(*mut c_char, usize) -> usize) -> String {
    let mut buf = vec![0u8; 1024];
    let n = read(buf.as_mut_ptr().cast(), buf.len());
    let n = n.min(buf.len().saturating_sub(1));
    String::from_utf8_lossy(&buf[..n]).into_owned()
}

/// Prove the C ABI is linked and a headless engine can be created.
pub fn ffi_linked() -> bool {
    let engine = Engine::headless();
    engine.is_alive()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn headless_engine_links_ulm_ffi() {
        assert!(ffi_linked());
        let mut engine = Engine::headless();
        assert_eq!(engine.state(), PlayState::Stopped);
        engine.set_volume(0.78);
        assert!((engine.volume() - 0.78).abs() < 0.001);
        assert!(engine.apply_preset("Rock"));
        assert!(engine.eq_band(0) > 0.0);
        engine.set_eq_enabled(true);
        assert!(engine.eq_enabled());
    }
}
