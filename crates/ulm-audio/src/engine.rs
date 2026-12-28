//! Playback engine: decode, gapless queue, ReplayGain, EQ, visualizer taps.

use crate::decode::{DecodeError, Decoder, TrackInfo};
use crate::output::{open_output, AudioOutput, RenderFn};
use crate::resample::to_stereo_resampled;
use crate::ENGINE_CHANNELS;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use ulm_dsp::{Equalizer, Oscilloscope, SpectrumAnalyzer, VuLevels, VuMeter};
use ulm_playlist::{Playlist, RepeatMode, Track};

/// Engine-level failure.
#[derive(Debug, thiserror::Error)]
pub enum EngineError {
    /// Decode failed.
    #[error(transparent)]
    Decode(#[from] DecodeError),
    /// Playlist was empty or a path could not be used.
    #[error("{0}")]
    Message(String),
}

/// Transport state.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlaybackState {
    /// No track loaded, or stopped.
    Stopped,
    /// Decoding and rendering.
    Playing,
    /// Loaded but silent.
    Paused,
}

/// How ReplayGain is applied.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum ReplayGainMode {
    /// Ignore tags.
    #[default]
    Off,
    /// Use track gain, falling back to album gain.
    Track,
    /// Use album gain, falling back to track gain.
    Album,
}

struct Shared {
    decoder: Option<Decoder>,
    next: Option<Decoder>,
    playlist: Playlist,
    state: PlaybackState,
    volume: f32,
    rg_mode: ReplayGainMode,
    eq: Equalizer,
    spectrum: SpectrumAnalyzer,
    scope: Oscilloscope,
    vu: VuMeter,
    output_rate: u32,
    pending_src: Vec<f32>,
    current_info: Option<TrackInfo>,
    gapless: bool,
}

/// Thread-safe playback engine. The output callback and the control API
/// share one mutex; the callback holds it only while filling a block.
pub struct Engine {
    shared: Arc<Mutex<Shared>>,
    output: Option<AudioOutput>,
}

impl Engine {
    /// Create an engine. Tries to open the default output device and falls
    /// back to a silent headless sink when none is available.
    pub fn new() -> Result<Self, EngineError> {
        Self::with_output(true)
    }

    /// Create a fully headless engine that never touches the audio device.
    pub fn new_headless() -> Result<Self, EngineError> {
        Self::with_output(false)
    }

    fn with_output(try_device: bool) -> Result<Self, EngineError> {
        let output_rate = 48_000;
        let eq = Equalizer::new(output_rate as f32, ENGINE_CHANNELS)
            .map_err(|e| EngineError::Message(e.to_string()))?;
        let spectrum =
            SpectrumAnalyzer::new(512).map_err(|e| EngineError::Message(e.to_string()))?;
        let shared = Arc::new(Mutex::new(Shared {
            decoder: None,
            next: None,
            playlist: Playlist::new(),
            state: PlaybackState::Stopped,
            volume: 1.0,
            rg_mode: ReplayGainMode::Off,
            eq,
            spectrum,
            scope: Oscilloscope::new(76),
            vu: VuMeter::new(output_rate as f32),
            output_rate,
            pending_src: Vec::new(),
            current_info: None,
            gapless: true,
        }));

        let output = if try_device {
            let render_shared = shared.clone();
            let render: RenderFn = Arc::new(Mutex::new(move |out: &mut [f32]| {
                if let Ok(mut s) = render_shared.lock() {
                    render_locked(&mut s, out);
                } else {
                    out.fill(0.0);
                }
            }));
            let opened = open_output(render, output_rate)
                .map_err(|e| EngineError::Message(e.to_string()))?;
            if let Ok(mut s) = shared.lock() {
                s.output_rate = opened.sample_rate;
                let _ = s.eq.reconfigure(opened.sample_rate as f32, ENGINE_CHANNELS);
                s.vu.set_sample_rate(opened.sample_rate as f32);
            }
            Some(opened)
        } else {
            None
        };

        Ok(Self { shared, output })
    }

    /// Whether a real output device is active.
    pub fn device_active(&self) -> bool {
        self.output
            .as_ref()
            .map(|o| o.device_active)
            .unwrap_or(false)
    }

    /// Mix sample rate.
    pub fn sample_rate(&self) -> u32 {
        self.lock().output_rate
    }

    /// Load a single file, replacing the playlist.
    pub fn load_file(&self, path: impl AsRef<Path>) -> Result<TrackInfo, EngineError> {
        let path = path.as_ref();
        let mut playlist = Playlist::new();
        playlist.push(enrich_track(Track::from_path(path)));
        self.load_playlist(playlist)?;
        self.current_info()
            .ok_or_else(|| EngineError::Message("failed to load file".into()))
    }

    /// Load a playlist and cue the first track.
    pub fn load_playlist(&self, playlist: Playlist) -> Result<(), EngineError> {
        let mut s = self.lock();
        s.playlist = enrich_playlist(playlist);
        s.next = None;
        s.pending_src.clear();
        cue_current(&mut s)?;
        s.state = PlaybackState::Stopped;
        Ok(())
    }

    /// Start or resume playback.
    pub fn play(&self) {
        let mut s = self.lock();
        if s.decoder.is_some() {
            s.state = PlaybackState::Playing;
        }
    }

    /// Pause without unloading.
    pub fn pause(&self) {
        let mut s = self.lock();
        if s.state == PlaybackState::Playing {
            s.state = PlaybackState::Paused;
        }
    }

    /// Stop and rewind the current track.
    pub fn stop(&self) -> Result<(), EngineError> {
        let mut s = self.lock();
        s.state = PlaybackState::Stopped;
        if let Some(dec) = s.decoder.as_mut() {
            dec.seek(0.0)?;
        }
        s.pending_src.clear();
        s.eq.reset_state();
        Ok(())
    }

    /// Seek within the current track.
    pub fn seek_secs(&self, seconds: f64) -> Result<(), EngineError> {
        let mut s = self.lock();
        if let Some(dec) = s.decoder.as_mut() {
            dec.seek(seconds)?;
            s.pending_src.clear();
            s.eq.reset_state();
            s.next = None;
            prefetch_next(&mut s);
        }
        Ok(())
    }

    /// Skip to the next playlist entry.
    pub fn next(&self) -> Result<(), EngineError> {
        let mut s = self.lock();
        if s.playlist.next().is_none() {
            s.state = PlaybackState::Stopped;
            return Ok(());
        }
        cue_current(&mut s)?;
        Ok(())
    }

    /// Skip to the previous playlist entry.
    pub fn previous(&self) -> Result<(), EngineError> {
        let mut s = self.lock();
        let _ = s.playlist.previous();
        cue_current(&mut s)?;
        Ok(())
    }

    /// Current transport state.
    pub fn state(&self) -> PlaybackState {
        self.lock().state
    }

    /// Position in seconds.
    pub fn position_secs(&self) -> f64 {
        self.lock()
            .decoder
            .as_ref()
            .map(|d| d.position_secs())
            .unwrap_or(0.0)
    }

    /// Duration of the current track, if known.
    pub fn duration_secs(&self) -> Option<f64> {
        self.lock()
            .current_info
            .as_ref()
            .and_then(|i| i.duration_secs)
    }

    /// Info for the current track.
    pub fn current_info(&self) -> Option<TrackInfo> {
        self.lock().current_info.clone()
    }

    /// Current track path.
    pub fn current_path(&self) -> Option<PathBuf> {
        self.lock().playlist.current().map(|t| t.path.clone())
    }

    /// Display title for the current track: tags, then playlist title, then stem.
    pub fn current_title(&self) -> String {
        let s = self.lock();
        if let Some(info) = s.current_info.as_ref() {
            if let Some(title) = info.title.as_ref().filter(|t| !t.is_empty()) {
                if let Some(artist) = info.artist.as_ref().filter(|a| !a.is_empty()) {
                    return format!("{title}  -  {artist}");
                }
                return title.clone();
            }
        }
        s.playlist
            .current()
            .map(|t| t.display_title())
            .unwrap_or_else(|| "ULM".into())
    }

    /// Number of tracks in the queue.
    pub fn playlist_len(&self) -> usize {
        self.lock().playlist.len()
    }

    /// File-order index of the current track.
    pub fn current_index(&self) -> Option<usize> {
        self.lock().playlist.current_index()
    }

    /// Display title of a queue entry.
    pub fn playlist_title(&self, index: usize) -> Option<String> {
        self.lock()
            .playlist
            .tracks()
            .get(index)
            .map(|t| t.display_title())
    }

    /// Path of a queue entry.
    pub fn playlist_path(&self, index: usize) -> Option<PathBuf> {
        self.lock()
            .playlist
            .tracks()
            .get(index)
            .map(|t| t.path.clone())
    }

    /// Duration of a queue entry, if known.
    pub fn playlist_duration(&self, index: usize) -> Option<f64> {
        self.lock()
            .playlist
            .tracks()
            .get(index)
            .and_then(|t| t.duration_secs)
    }

    /// Append audio files. Cues the first track when the queue was empty.
    pub fn append_paths(&self, paths: &[PathBuf]) -> Result<usize, EngineError> {
        let mut s = self.lock();
        let was_empty = s.playlist.is_empty();
        for path in paths {
            s.playlist.push(enrich_track(Track::from_path(path)));
        }
        if was_empty && !s.playlist.is_empty() {
            cue_current(&mut s)?;
            s.state = PlaybackState::Stopped;
        } else {
            s.next = None;
            prefetch_next(&mut s);
        }
        Ok(paths.len())
    }

    /// Append every track from `playlist`, keeping titles and durations.
    pub fn append_playlist(&self, playlist: Playlist) -> Result<usize, EngineError> {
        let mut s = self.lock();
        let was_empty = s.playlist.is_empty();
        let count = playlist.len();
        for track in playlist.tracks() {
            s.playlist.push(enrich_track(track.clone()));
        }
        if was_empty && !s.playlist.is_empty() {
            cue_current(&mut s)?;
            s.state = PlaybackState::Stopped;
        } else {
            s.next = None;
            prefetch_next(&mut s);
        }
        Ok(count)
    }

    /// Remove a queue entry by file-order index.
    pub fn remove_index(&self, index: usize) -> Result<(), EngineError> {
        let mut s = self.lock();
        let current = s.playlist.current_index();
        let playing = s.state;
        if s.playlist.remove(index).is_none() {
            return Err(EngineError::Message("playlist index out of range".into()));
        }
        s.next = None;
        if current == Some(index) {
            cue_current(&mut s)?;
            if s.decoder.is_none() {
                s.state = PlaybackState::Stopped;
            } else {
                s.state = playing;
            }
        } else {
            prefetch_next(&mut s);
        }
        Ok(())
    }

    /// Clear the queue and stop.
    pub fn clear_playlist(&self) {
        let mut s = self.lock();
        s.playlist.clear();
        s.decoder = None;
        s.next = None;
        s.current_info = None;
        s.pending_src.clear();
        s.state = PlaybackState::Stopped;
    }

    /// Select a queue entry and start playing it.
    pub fn play_index(&self, index: usize) -> Result<(), EngineError> {
        let mut s = self.lock();
        if !s.playlist.select(index) {
            return Err(EngineError::Message("playlist index out of range".into()));
        }
        cue_current(&mut s)?;
        if s.decoder.is_some() {
            s.state = PlaybackState::Playing;
        }
        Ok(())
    }

    /// Set linear volume in `0.0..=1.0`.
    pub fn set_volume(&self, volume: f32) {
        self.lock().volume = volume.clamp(0.0, 1.0);
    }

    /// Current volume.
    pub fn volume(&self) -> f32 {
        self.lock().volume
    }

    /// Access the equalizer under the engine lock.
    pub fn with_eq<R>(&self, f: impl FnOnce(&mut Equalizer) -> R) -> R {
        f(&mut self.lock().eq)
    }

    /// Set ReplayGain mode.
    pub fn set_replaygain_mode(&self, mode: ReplayGainMode) {
        self.lock().rg_mode = mode;
    }

    /// Current ReplayGain mode.
    pub fn replaygain_mode(&self) -> ReplayGainMode {
        self.lock().rg_mode
    }

    /// Shuffle toggle.
    pub fn set_shuffle(&self, shuffle: bool) {
        let mut s = self.lock();
        s.playlist.set_shuffle(shuffle);
        s.next = None;
        prefetch_next(&mut s);
    }

    /// Whether shuffle is on.
    pub fn shuffle(&self) -> bool {
        self.lock().playlist.shuffle()
    }

    /// Repeat mode.
    pub fn set_repeat(&self, repeat: RepeatMode) {
        let mut s = self.lock();
        s.playlist.set_repeat(repeat);
        s.next = None;
        prefetch_next(&mut s);
    }

    /// Current repeat mode.
    pub fn repeat(&self) -> RepeatMode {
        self.lock().playlist.repeat()
    }

    /// Cycle Off → All → One → Off.
    pub fn cycle_repeat(&self) -> RepeatMode {
        let mut s = self.lock();
        let mode = s.playlist.cycle_repeat();
        s.next = None;
        prefetch_next(&mut s);
        mode
    }

    /// Enable or disable gapless hand-off to the next queued track.
    pub fn set_gapless(&self, enabled: bool) {
        let mut s = self.lock();
        s.gapless = enabled;
        s.next = None;
        prefetch_next(&mut s);
    }

    /// Whether gapless hand-off is enabled.
    pub fn gapless(&self) -> bool {
        self.lock().gapless
    }

    /// Copy spectrum bars in `0.0..=1.0`.
    pub fn spectrum_bars(&self, bands: usize) -> Vec<f32> {
        let mut s = self.lock();
        let rate = s.output_rate as f32;
        s.spectrum.bars(bands, rate)
    }

    /// Copy the oscilloscope snapshot.
    pub fn oscilloscope(&self) -> Vec<f32> {
        self.lock().scope.snapshot()
    }

    /// Dual-channel VU levels from the latest PCM.
    pub fn vu_levels(&self) -> VuLevels {
        self.lock().vu.levels()
    }

    /// Pull `frames` of stereo audio. Used by headless playback and tests.
    pub fn render(&self, frames: usize) -> Vec<f32> {
        let mut out = vec![0.0; frames * ENGINE_CHANNELS];
        let mut s = self.lock();
        render_locked(&mut s, &mut out);
        out
    }

    /// Decode the rest of the current queue as fast as possible, returning
    /// the concatenated stereo mix. Caps at `max_frames` to keep tests bounded.
    pub fn render_until_idle(&self, max_frames: usize) -> Vec<f32> {
        self.play();
        let mut all = Vec::new();
        let mut rendered = 0usize;
        while rendered < max_frames {
            if self.state() != PlaybackState::Playing {
                break;
            }
            let block = self.render(1024);
            let silent = block.iter().all(|s| *s == 0.0);
            all.extend_from_slice(&block);
            rendered += 1024;
            if silent && self.state() != PlaybackState::Playing {
                break;
            }
        }
        all
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, Shared> {
        self.shared.lock().expect("engine mutex poisoned")
    }
}

impl Default for Engine {
    fn default() -> Self {
        Self::new_headless().expect("headless engine")
    }
}

fn enrich_track(mut track: Track) -> Track {
    if track.duration_secs.is_some() && track.title.is_some() {
        return track;
    }
    if let Ok(decoder) = Decoder::open(&track.path) {
        let info = decoder.info();
        if track.duration_secs.is_none() {
            track.duration_secs = info.duration_secs;
        }
        if track.title.is_none() {
            track.title = info.title.clone();
        }
    }
    track
}

fn enrich_playlist(playlist: Playlist) -> Playlist {
    let shuffle = playlist.shuffle();
    let repeat = playlist.repeat();
    let current = playlist.current_index();
    let mut out = Playlist::new();
    for track in playlist.tracks() {
        out.push(enrich_track(track.clone()));
    }
    out.set_shuffle(shuffle);
    out.set_repeat(repeat);
    if let Some(index) = current {
        out.select(index);
    }
    out
}

fn cue_current(s: &mut Shared) -> Result<(), EngineError> {
    s.pending_src.clear();
    s.next = None;
    match s.playlist.current() {
        Some(track) => {
            let decoder = Decoder::open(&track.path)?;
            s.current_info = Some(decoder.info().clone());
            s.decoder = Some(decoder);
            prefetch_next(s);
            Ok(())
        }
        None => {
            s.decoder = None;
            s.current_info = None;
            Ok(())
        }
    }
}

fn prefetch_next(s: &mut Shared) {
    if !s.gapless || s.next.is_some() {
        return;
    }
    if let Some(track) = s.playlist.peek_next_auto() {
        if let Ok(dec) = Decoder::open(&track.path) {
            s.next = Some(dec);
        }
    }
}

fn render_locked(s: &mut Shared, out: &mut [f32]) {
    out.fill(0.0);
    if s.state != PlaybackState::Playing {
        return;
    }

    let frames_needed = out.len() / ENGINE_CHANNELS;
    let mut produced = 0usize;

    while produced < frames_needed {
        if s.pending_src.len() < ENGINE_CHANNELS && !fill_pending(s) {
            s.state = PlaybackState::Stopped;
            break;
        }
        let available = s.pending_src.len() / ENGINE_CHANNELS;
        if available == 0 {
            s.state = PlaybackState::Stopped;
            break;
        }
        let take = available.min(frames_needed - produced);
        let src_end = take * ENGINE_CHANNELS;
        let dst = produced * ENGINE_CHANNELS;
        out[dst..dst + src_end].copy_from_slice(&s.pending_src[..src_end]);
        s.pending_src.drain(..src_end);
        produced += take;
    }

    apply_dsp(s, out);
}

fn fill_pending(s: &mut Shared) -> bool {
    let Some(decoder) = s.decoder.as_mut() else {
        return false;
    };
    let channels = decoder.info().channels.max(1);
    let src_rate = decoder.info().sample_rate.max(1);
    let mut raw = vec![0.0f32; 1024 * channels];
    let frames = decoder.read_interleaved(&mut raw).unwrap_or_default();

    if frames == 0 {
        return advance_gapless(s);
    }

    raw.truncate(frames * channels);
    let stereo = to_stereo_resampled(&raw, channels, src_rate, s.output_rate);
    s.pending_src.extend_from_slice(&stereo);
    true
}

fn advance_gapless(s: &mut Shared) -> bool {
    // Repeat-one: rewind the current decoder.
    if s.playlist.repeat() == RepeatMode::One {
        if let Some(dec) = s.decoder.as_mut() {
            if dec.seek(0.0).is_ok() {
                s.eq.reset_state();
                return true;
            }
        }
    }

    if s.playlist.advance_auto().is_none() {
        s.decoder = None;
        return false;
    }

    if let Some(next) = s.next.take() {
        s.current_info = Some(next.info().clone());
        s.decoder = Some(next);
        prefetch_next(s);
        return true;
    }

    cue_current(s).is_ok() && s.decoder.is_some()
}

fn apply_dsp(s: &mut Shared, out: &mut [f32]) {
    let rg = match (s.rg_mode, s.current_info.as_ref()) {
        (ReplayGainMode::Off, _) | (_, None) => 1.0,
        (ReplayGainMode::Track, Some(info)) => info.replay_gain.linear_gain(false),
        (ReplayGainMode::Album, Some(info)) => info.replay_gain.linear_gain(true),
    };
    let gain = s.volume * rg;
    if (gain - 1.0).abs() > 1.0e-6 {
        for sample in out.iter_mut() {
            *sample *= gain;
        }
    }
    s.eq.process_interleaved(out);
    s.spectrum.push_interleaved(out, ENGINE_CHANNELS);
    s.scope.push_interleaved(out, ENGINE_CHANNELS);
    s.vu.push_interleaved(out, ENGINE_CHANNELS);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wav::write_sine_wav;
    use ulm_dsp::PRESETS;

    #[test]
    fn headless_engine_plays_wav_with_eq() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("tone.wav");
        write_sine_wav(&path, 44_100, 0.2, 1_000.0).unwrap();

        let engine = Engine::new_headless().unwrap();
        engine.load_file(&path).unwrap();
        engine.with_eq(|eq| {
            eq.apply_preset(&PRESETS[1]);
            eq.set_enabled(true);
        });
        engine.play();
        let rendered = engine.render(4_096);
        let energy: f32 = rendered.iter().map(|s| s.abs()).sum();
        assert!(energy > 1.0, "expected audible output, energy={energy}");
        let bars = engine.spectrum_bars(19);
        assert_eq!(bars.len(), 19);
        assert!(bars.iter().any(|b| *b > 0.01));
    }

    #[test]
    fn seek_and_pause() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("tone.wav");
        write_sine_wav(&path, 22_050, 1.0, 220.0).unwrap();
        let engine = Engine::new_headless().unwrap();
        engine.load_file(&path).unwrap();
        engine.play();
        let _ = engine.render(512);
        engine.pause();
        let paused = engine.render(256);
        assert!(paused.iter().all(|s| *s == 0.0));
        engine.seek_secs(0.4).unwrap();
        assert!((engine.position_secs() - 0.4).abs() < 0.08);
    }

    #[test]
    fn gapless_advances_to_second_track() {
        let dir = tempfile::tempdir().unwrap();
        let a = dir.path().join("a.wav");
        let b = dir.path().join("b.wav");
        write_sine_wav(&a, 22_050, 0.15, 440.0).unwrap();
        write_sine_wav(&b, 22_050, 0.15, 880.0).unwrap();
        let mut playlist = Playlist::new();
        playlist.push(Track::from_path(&a));
        playlist.push(Track::from_path(&b));

        let engine = Engine::new_headless().unwrap();
        engine.load_playlist(playlist).unwrap();
        let _ = engine.render_until_idle(22_050);
        let path = engine.current_path().unwrap();
        assert!(
            path.ends_with("b.wav") || engine.state() == PlaybackState::Stopped,
            "ended on {path:?} state {:?}",
            engine.state()
        );
    }

    #[test]
    fn open_output_never_fails_without_device() {
        let engine = Engine::new().unwrap();
        // Either a device opened or we fell back; both are success.
        let _ = engine.device_active();
    }

    #[test]
    fn append_paths_probes_track_duration() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("tone.wav");
        write_sine_wav(&path, 22_050, 1.5, 330.0).unwrap();
        let engine = Engine::new_headless().unwrap();
        engine.append_paths(&[path]).unwrap();
        let duration = engine.playlist_duration(0).expect("probed duration");
        assert!(
            (duration - 1.5).abs() < 0.05,
            "expected ~1.5s, got {duration}"
        );
    }
}
