//! C ABI for the Ulm core. Native AppKit and Win32 shells link this crate
//! and include `include/ulm.h`.
//!
//! Every function that takes an engine pointer is a no-op or returns an
//! error when the pointer is null. Strings are UTF-8 and NUL-terminated.

#![allow(clippy::missing_safety_doc)]

mod analyzer;
mod skin;

pub use analyzer::{
    ulm_analyzer_create, ulm_analyzer_destroy, ulm_analyzer_oscilloscope, ulm_analyzer_push,
    ulm_analyzer_spectrum, ulm_analyzer_vu, UlmAnalyzer,
};

pub use skin::{
    ulm_skin_copy_sprite, ulm_skin_destroy, ulm_skin_has_sprite, ulm_skin_kind,
    ulm_skin_last_error, ulm_skin_load, ulm_skin_name, ulm_skin_render, ulm_skin_sprite_height,
    ulm_skin_sprite_width, ulm_skin_token_rgb, ulm_skin_vis_rgb, UlmRenderTarget, UlmScale,
    UlmSkin, UlmSkinToken,
};

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::PathBuf;
use std::ptr;
use ulm_audio::{Engine, PlaybackState, ReplayGainMode};
use ulm_dsp::BAND_COUNT;
use ulm_playlist::{format_from_path, load_playlist_file, RepeatMode};

/// Opaque engine handle.
pub struct UlmEngine {
    inner: Engine,
    last_error: Option<CString>,
}

/// Status codes returned by fallible calls.
#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UlmStatus {
    /// Success.
    UlmStatusOk = 0,
    /// A required pointer was null.
    UlmStatusNullPointer = 1,
    /// Path was not valid UTF-8 or the file could not be opened.
    UlmStatusInvalidPath = 2,
    /// Decode or engine failure.
    UlmStatusPlayback = 3,
    /// Argument was out of range.
    UlmStatusInvalidArgument = 4,
}

/// Transport state mirrored for C.
#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UlmPlaybackState {
    /// Stopped.
    UlmPlaybackStopped = 0,
    /// Playing.
    UlmPlaybackPlaying = 1,
    /// Paused.
    UlmPlaybackPaused = 2,
}

/// Repeat mode mirrored for C.
#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UlmRepeatMode {
    /// Stop at end of list.
    UlmRepeatOff = 0,
    /// Repeat current track.
    UlmRepeatOne = 1,
    /// Loop the list.
    UlmRepeatAll = 2,
}

/// ReplayGain mode mirrored for C.
#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UlmReplayGainMode {
    /// Disabled.
    UlmReplayGainOff = 0,
    /// Track gain.
    UlmReplayGainTrack = 1,
    /// Album gain.
    UlmReplayGainAlbum = 2,
}

fn set_error(engine: &mut UlmEngine, message: impl Into<String>) {
    engine.last_error = CString::new(message.into()).ok();
}

unsafe fn engine_mut<'a>(engine: *mut UlmEngine) -> Option<&'a mut UlmEngine> {
    engine.as_mut()
}

unsafe fn engine_ref<'a>(engine: *const UlmEngine) -> Option<&'a UlmEngine> {
    engine.as_ref()
}

/// Create an engine. Tries the default output device, then falls back to headless.
#[no_mangle]
pub extern "C" fn ulm_engine_create() -> *mut UlmEngine {
    match Engine::new() {
        Ok(inner) => Box::into_raw(Box::new(UlmEngine {
            inner,
            last_error: None,
        })),
        Err(_) => ptr::null_mut(),
    }
}

/// Create a headless engine that never opens an audio device.
#[no_mangle]
pub extern "C" fn ulm_engine_create_headless() -> *mut UlmEngine {
    match Engine::new_headless() {
        Ok(inner) => Box::into_raw(Box::new(UlmEngine {
            inner,
            last_error: None,
        })),
        Err(_) => ptr::null_mut(),
    }
}

/// Destroy an engine created by [`ulm_engine_create`] or [`ulm_engine_create_headless`].
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_destroy(engine: *mut UlmEngine) {
    if !engine.is_null() {
        drop(Box::from_raw(engine));
    }
}

/// Last error message, or null. Valid until the next call on this engine.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_last_error(engine: *const UlmEngine) -> *const c_char {
    match engine_ref(engine) {
        Some(e) => e
            .last_error
            .as_ref()
            .map(|s| s.as_ptr())
            .unwrap_or(ptr::null()),
        None => ptr::null(),
    }
}

/// Load a single audio file.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_load_file(
    engine: *mut UlmEngine,
    path: *const c_char,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    let Some(path) = cstr_to_str(path) else {
        set_error(engine, "path is null or not UTF-8");
        return UlmStatus::UlmStatusInvalidPath;
    };
    match engine.inner.load_file(path) {
        Ok(_) => UlmStatus::UlmStatusOk,
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusPlayback
        }
    }
}

/// Load an m3u, m3u8, or pls playlist.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_load_playlist(
    engine: *mut UlmEngine,
    path: *const c_char,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    let Some(path) = cstr_to_str(path) else {
        set_error(engine, "path is null or not UTF-8");
        return UlmStatus::UlmStatusInvalidPath;
    };
    match load_playlist_file(std::path::Path::new(path)) {
        Ok(list) => match engine.inner.load_playlist(list) {
            Ok(()) => UlmStatus::UlmStatusOk,
            Err(err) => {
                set_error(engine, err.to_string());
                UlmStatus::UlmStatusPlayback
            }
        },
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusPlayback
        }
    }
}

/// Replace the queue with a single path and start playing.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_play(engine: *mut UlmEngine) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    engine.inner.play();
    UlmStatus::UlmStatusOk
}

/// Pause playback.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_pause(engine: *mut UlmEngine) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    engine.inner.pause();
    UlmStatus::UlmStatusOk
}

/// Stop and rewind.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_stop(engine: *mut UlmEngine) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    match engine.inner.stop() {
        Ok(()) => UlmStatus::UlmStatusOk,
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusPlayback
        }
    }
}

/// Seek to `seconds` from the start of the current track.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_seek_secs(engine: *mut UlmEngine, seconds: f64) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    match engine.inner.seek_secs(seconds) {
        Ok(()) => UlmStatus::UlmStatusOk,
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusPlayback
        }
    }
}

/// Skip to the next track.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_next(engine: *mut UlmEngine) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    match engine.inner.next() {
        Ok(()) => UlmStatus::UlmStatusOk,
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusPlayback
        }
    }
}

/// Skip to the previous track.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_previous(engine: *mut UlmEngine) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    match engine.inner.previous() {
        Ok(()) => UlmStatus::UlmStatusOk,
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusPlayback
        }
    }
}

/// Current transport state.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_state(engine: *const UlmEngine) -> UlmPlaybackState {
    match engine_ref(engine).map(|e| e.inner.state()) {
        Some(PlaybackState::Playing) => UlmPlaybackState::UlmPlaybackPlaying,
        Some(PlaybackState::Paused) => UlmPlaybackState::UlmPlaybackPaused,
        _ => UlmPlaybackState::UlmPlaybackStopped,
    }
}

/// Position in seconds.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_position_secs(engine: *const UlmEngine) -> f64 {
    engine_ref(engine)
        .map(|e| e.inner.position_secs())
        .unwrap_or(0.0)
}

/// Duration in seconds, or negative if unknown.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_duration_secs(engine: *const UlmEngine) -> f64 {
    engine_ref(engine)
        .and_then(|e| e.inner.duration_secs())
        .unwrap_or(-1.0)
}

/// Set volume in `0.0..=1.0`.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_set_volume(engine: *mut UlmEngine, volume: f32) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    engine.inner.set_volume(volume);
    UlmStatus::UlmStatusOk
}

/// Enable or disable the equalizer.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_set_eq_enabled(
    engine: *mut UlmEngine,
    enabled: bool,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    engine.inner.with_eq(|eq| eq.set_enabled(enabled));
    UlmStatus::UlmStatusOk
}

/// Set preamp in dB.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_set_preamp_db(engine: *mut UlmEngine, db: f32) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    engine.inner.with_eq(|eq| eq.set_preamp_db(db));
    UlmStatus::UlmStatusOk
}

/// Set one EQ band in dB. `band` is `0..10`.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_set_eq_band(
    engine: *mut UlmEngine,
    band: u32,
    db: f32,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    if band as usize >= BAND_COUNT {
        set_error(engine, "EQ band out of range");
        return UlmStatus::UlmStatusInvalidArgument;
    }
    match engine.inner.with_eq(|eq| eq.set_band_db(band as usize, db)) {
        Ok(()) => UlmStatus::UlmStatusOk,
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusInvalidArgument
        }
    }
}

/// Apply a factory preset by name.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_apply_preset(
    engine: *mut UlmEngine,
    name: *const c_char,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    let Some(name) = cstr_to_str(name) else {
        set_error(engine, "preset name is null or not UTF-8");
        return UlmStatus::UlmStatusInvalidArgument;
    };
    match ulm_dsp::preset_by_name(name) {
        Some(preset) => {
            engine.inner.with_eq(|eq| eq.apply_preset(preset));
            UlmStatus::UlmStatusOk
        }
        None => {
            set_error(engine, "unknown preset");
            UlmStatus::UlmStatusInvalidArgument
        }
    }
}

/// Set shuffle.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_set_shuffle(
    engine: *mut UlmEngine,
    shuffle: bool,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    engine.inner.set_shuffle(shuffle);
    UlmStatus::UlmStatusOk
}

/// Set repeat mode.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_set_repeat(
    engine: *mut UlmEngine,
    mode: UlmRepeatMode,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    let repeat = match mode {
        UlmRepeatMode::UlmRepeatOff => RepeatMode::Off,
        UlmRepeatMode::UlmRepeatOne => RepeatMode::One,
        UlmRepeatMode::UlmRepeatAll => RepeatMode::All,
    };
    engine.inner.set_repeat(repeat);
    UlmStatus::UlmStatusOk
}

/// Set ReplayGain mode.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_set_replaygain(
    engine: *mut UlmEngine,
    mode: UlmReplayGainMode,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    let rg = match mode {
        UlmReplayGainMode::UlmReplayGainOff => ReplayGainMode::Off,
        UlmReplayGainMode::UlmReplayGainTrack => ReplayGainMode::Track,
        UlmReplayGainMode::UlmReplayGainAlbum => ReplayGainMode::Album,
    };
    engine.inner.set_replaygain_mode(rg);
    UlmStatus::UlmStatusOk
}

/// Write up to `bands` spectrum values into `out`. Returns the number written.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_spectrum(
    engine: *mut UlmEngine,
    out: *mut f32,
    bands: usize,
) -> usize {
    let Some(engine) = engine_mut(engine) else {
        return 0;
    };
    if out.is_null() || bands == 0 {
        return 0;
    }
    let bars = engine.inner.spectrum_bars(bands);
    let n = bars.len().min(bands);
    ptr::copy_nonoverlapping(bars.as_ptr(), out, n);
    n
}

/// Render `frames` of stereo audio into `out` (length `frames * 2`). Headless use.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_render(
    engine: *mut UlmEngine,
    out: *mut f32,
    frames: usize,
) -> usize {
    let Some(engine) = engine_mut(engine) else {
        return 0;
    };
    if out.is_null() || frames == 0 {
        return 0;
    }
    let rendered = engine.inner.render(frames);
    ptr::copy_nonoverlapping(rendered.as_ptr(), out, rendered.len());
    frames
}

/// Current volume in `0.0..=1.0`.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_volume(engine: *const UlmEngine) -> f32 {
    engine_ref(engine).map(|e| e.inner.volume()).unwrap_or(0.0)
}

/// Whether shuffle is on.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_shuffle(engine: *const UlmEngine) -> bool {
    engine_ref(engine)
        .map(|e| e.inner.shuffle())
        .unwrap_or(false)
}

/// Current repeat mode.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_repeat(engine: *const UlmEngine) -> UlmRepeatMode {
    match engine_ref(engine).map(|e| e.inner.repeat()) {
        Some(RepeatMode::One) => UlmRepeatMode::UlmRepeatOne,
        Some(RepeatMode::All) => UlmRepeatMode::UlmRepeatAll,
        _ => UlmRepeatMode::UlmRepeatOff,
    }
}

/// Cycle Off → All → One → Off. Returns the new mode.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_cycle_repeat(engine: *mut UlmEngine) -> UlmRepeatMode {
    let Some(engine) = engine_mut(engine) else {
        return UlmRepeatMode::UlmRepeatOff;
    };
    match engine.inner.cycle_repeat() {
        RepeatMode::One => UlmRepeatMode::UlmRepeatOne,
        RepeatMode::All => UlmRepeatMode::UlmRepeatAll,
        RepeatMode::Off => UlmRepeatMode::UlmRepeatOff,
    }
}

/// Current ReplayGain mode.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_replaygain(engine: *const UlmEngine) -> UlmReplayGainMode {
    match engine_ref(engine).map(|e| e.inner.replaygain_mode()) {
        Some(ReplayGainMode::Track) => UlmReplayGainMode::UlmReplayGainTrack,
        Some(ReplayGainMode::Album) => UlmReplayGainMode::UlmReplayGainAlbum,
        _ => UlmReplayGainMode::UlmReplayGainOff,
    }
}

/// Whether the equalizer is enabled.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_eq_enabled(engine: *const UlmEngine) -> bool {
    engine_ref(engine)
        .map(|e| e.inner.with_eq(|eq| eq.enabled()))
        .unwrap_or(false)
}

/// Preamp in dB.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_preamp_db(engine: *const UlmEngine) -> f32 {
    engine_ref(engine)
        .map(|e| e.inner.with_eq(|eq| eq.preamp_db()))
        .unwrap_or(0.0)
}

/// Gain of one EQ band in dB. Returns 0 if the band is out of range.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_eq_band(engine: *const UlmEngine, band: u32) -> f32 {
    engine_ref(engine)
        .and_then(|e| e.inner.with_eq(|eq| eq.band_db(band as usize).ok()))
        .unwrap_or(0.0)
}

/// Enable or disable gapless hand-off.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_set_gapless(
    engine: *mut UlmEngine,
    enabled: bool,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    engine.inner.set_gapless(enabled);
    UlmStatus::UlmStatusOk
}

/// Whether gapless hand-off is enabled.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_gapless(engine: *const UlmEngine) -> bool {
    engine_ref(engine)
        .map(|e| e.inner.gapless())
        .unwrap_or(false)
}

/// Whether a real output device is active.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_device_active(engine: *const UlmEngine) -> bool {
    engine_ref(engine)
        .map(|e| e.inner.device_active())
        .unwrap_or(false)
}

/// Mix sample rate in Hz.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_sample_rate(engine: *const UlmEngine) -> u32 {
    engine_ref(engine)
        .map(|e| e.inner.sample_rate())
        .unwrap_or(0)
}

/// Copy the current display title. Returns bytes written excluding NUL.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_title(
    engine: *const UlmEngine,
    out: *mut c_char,
    cap: usize,
) -> usize {
    match engine_ref(engine) {
        Some(e) => copy_str(&e.inner.current_title(), out, cap),
        None => 0,
    }
}

/// Copy the current artist tag, or empty. Returns bytes written excluding NUL.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_artist(
    engine: *const UlmEngine,
    out: *mut c_char,
    cap: usize,
) -> usize {
    match engine_ref(engine).and_then(|e| e.inner.current_info()) {
        Some(info) => copy_str(info.artist.as_deref().unwrap_or(""), out, cap),
        None => copy_str("", out, cap),
    }
}

/// Copy the current codec name. Returns bytes written excluding NUL.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_codec(
    engine: *const UlmEngine,
    out: *mut c_char,
    cap: usize,
) -> usize {
    match engine_ref(engine).and_then(|e| e.inner.current_info()) {
        Some(info) => copy_str(&info.codec, out, cap),
        None => copy_str("", out, cap),
    }
}

/// Copy the current track path. Returns bytes written excluding NUL.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_path(
    engine: *const UlmEngine,
    out: *mut c_char,
    cap: usize,
) -> usize {
    match engine_ref(engine).and_then(|e| e.inner.current_path()) {
        Some(path) => copy_str(&path.to_string_lossy(), out, cap),
        None => copy_str("", out, cap),
    }
}

/// Source sample rate of the current track, or 0.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_track_sample_rate(engine: *const UlmEngine) -> u32 {
    engine_ref(engine)
        .and_then(|e| e.inner.current_info())
        .map(|i| i.sample_rate)
        .unwrap_or(0)
}

/// Channel count of the current track, or 0.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_track_channels(engine: *const UlmEngine) -> u32 {
    engine_ref(engine)
        .and_then(|e| e.inner.current_info())
        .map(|i| i.channels as u32)
        .unwrap_or(0)
}

/// Number of tracks in the queue.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_len(engine: *const UlmEngine) -> usize {
    engine_ref(engine)
        .map(|e| e.inner.playlist_len())
        .unwrap_or(0)
}

/// File-order index of the current track, or `-1`.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_current(engine: *const UlmEngine) -> i32 {
    engine_ref(engine)
        .and_then(|e| e.inner.current_index())
        .map(|i| i as i32)
        .unwrap_or(-1)
}

/// Copy a queue entry title. Returns bytes written excluding NUL.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_title(
    engine: *const UlmEngine,
    index: usize,
    out: *mut c_char,
    cap: usize,
) -> usize {
    match engine_ref(engine).and_then(|e| e.inner.playlist_title(index)) {
        Some(title) => copy_str(&title, out, cap),
        None => 0,
    }
}

/// Copy a queue entry path. Returns bytes written excluding NUL.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_path(
    engine: *const UlmEngine,
    index: usize,
    out: *mut c_char,
    cap: usize,
) -> usize {
    match engine_ref(engine).and_then(|e| e.inner.playlist_path(index)) {
        Some(path) => copy_str(&path.to_string_lossy(), out, cap),
        None => 0,
    }
}

/// Duration of a queue entry in seconds, or negative if unknown.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_duration(
    engine: *const UlmEngine,
    index: usize,
) -> f64 {
    engine_ref(engine)
        .and_then(|e| e.inner.playlist_duration(index))
        .unwrap_or(-1.0)
}

/// Append an audio file or playlist to the queue.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_add(
    engine: *mut UlmEngine,
    path: *const c_char,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    let Some(path) = cstr_to_str(path) else {
        set_error(engine, "path is null or not UTF-8");
        return UlmStatus::UlmStatusInvalidPath;
    };
    let path_buf = PathBuf::from(path);
    if format_from_path(&path_buf).is_some() {
        match load_playlist_file(&path_buf) {
            Ok(list) => match engine.inner.append_playlist(list) {
                Ok(_) => UlmStatus::UlmStatusOk,
                Err(err) => {
                    set_error(engine, err.to_string());
                    UlmStatus::UlmStatusPlayback
                }
            },
            Err(err) => {
                set_error(engine, err.to_string());
                UlmStatus::UlmStatusPlayback
            }
        }
    } else {
        match engine.inner.append_paths(&[path_buf]) {
            Ok(_) => UlmStatus::UlmStatusOk,
            Err(err) => {
                set_error(engine, err.to_string());
                UlmStatus::UlmStatusPlayback
            }
        }
    }
}

/// Remove a queue entry by file-order index.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_remove(
    engine: *mut UlmEngine,
    index: usize,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    match engine.inner.remove_index(index) {
        Ok(()) => UlmStatus::UlmStatusOk,
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusInvalidArgument
        }
    }
}

/// Clear the queue and stop.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_clear(engine: *mut UlmEngine) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    engine.inner.clear_playlist();
    UlmStatus::UlmStatusOk
}

/// Select a queue entry and start playing it.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_playlist_play_index(
    engine: *mut UlmEngine,
    index: usize,
) -> UlmStatus {
    let Some(engine) = engine_mut(engine) else {
        return UlmStatus::UlmStatusNullPointer;
    };
    match engine.inner.play_index(index) {
        Ok(()) => UlmStatus::UlmStatusOk,
        Err(err) => {
            set_error(engine, err.to_string());
            UlmStatus::UlmStatusPlayback
        }
    }
}

/// Write up to `count` oscilloscope samples in `-1.0..=1.0`. Returns the number written.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_oscilloscope(
    engine: *mut UlmEngine,
    out: *mut f32,
    count: usize,
) -> usize {
    let Some(engine) = engine_mut(engine) else {
        return 0;
    };
    if out.is_null() || count == 0 {
        return 0;
    }
    let samples = engine.inner.oscilloscope();
    let n = samples.len().min(count);
    ptr::copy_nonoverlapping(samples.as_ptr(), out, n);
    n
}

/// Write 4 VU values: left RMS, right RMS, left peak, right peak in `0.0..=1.0`.
#[no_mangle]
pub unsafe extern "C" fn ulm_engine_vu(
    engine: *mut UlmEngine,
    out: *mut f32,
    count: usize,
) -> usize {
    let Some(engine) = engine_mut(engine) else {
        return 0;
    };
    if out.is_null() || count == 0 {
        return 0;
    }
    let levels = engine.inner.vu_levels();
    let values = [
        levels.left_rms,
        levels.right_rms,
        levels.left_peak,
        levels.right_peak,
    ];
    let n = values.len().min(count);
    ptr::copy_nonoverlapping(values.as_ptr(), out, n);
    n
}

pub(crate) fn cstr_to_str<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }.to_str().ok()
}

pub(crate) fn copy_str(text: &str, out: *mut c_char, cap: usize) -> usize {
    if out.is_null() || cap == 0 {
        return 0;
    }
    let bytes = text.as_bytes();
    let n = bytes.len().min(cap - 1);
    unsafe {
        ptr::copy_nonoverlapping(bytes.as_ptr(), out as *mut u8, n);
        *out.add(n) = 0;
    }
    n
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;
    use ulm_audio::write_sine_wav;

    #[test]
    fn ffi_headless_load_and_render() {
        let dir = tempfile_dir();
        let wav = dir.join("ffi.wav");
        write_sine_wav(&wav, 22_050, 0.2, 440.0).unwrap();

        unsafe {
            let engine = ulm_engine_create_headless();
            assert!(!engine.is_null());
            let path = CString::new(wav.to_str().unwrap()).unwrap();
            assert_eq!(
                ulm_engine_load_file(engine, path.as_ptr()),
                UlmStatus::UlmStatusOk
            );
            assert_eq!(ulm_engine_play(engine), UlmStatus::UlmStatusOk);
            let mut buf = vec![0.0f32; 512];
            let frames = ulm_engine_render(engine, buf.as_mut_ptr(), 256);
            assert_eq!(frames, 256);
            assert!(buf.iter().any(|s| s.abs() > 0.0));
            let mut bars = vec![0.0f32; 8];
            assert_eq!(ulm_engine_spectrum(engine, bars.as_mut_ptr(), 8), 8);
            ulm_engine_destroy(engine);
        }
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn null_engine_is_safe() {
        unsafe {
            assert_eq!(
                ulm_engine_play(ptr::null_mut()),
                UlmStatus::UlmStatusNullPointer
            );
            ulm_engine_destroy(ptr::null_mut());
        }
    }

    #[test]
    fn ffi_playlist_metadata_and_eq_round_trip() {
        let dir = tempfile_dir();
        let a = dir.join("one.wav");
        let b = dir.join("two.wav");
        write_sine_wav(&a, 22_050, 0.2, 440.0).unwrap();
        write_sine_wav(&b, 22_050, 0.2, 660.0).unwrap();

        unsafe {
            let engine = ulm_engine_create_headless();
            assert!(!engine.is_null());
            let path_a = CString::new(a.to_str().unwrap()).unwrap();
            let path_b = CString::new(b.to_str().unwrap()).unwrap();
            assert_eq!(
                ulm_engine_load_file(engine, path_a.as_ptr()),
                UlmStatus::UlmStatusOk
            );
            assert_eq!(
                ulm_engine_playlist_add(engine, path_b.as_ptr()),
                UlmStatus::UlmStatusOk
            );
            assert_eq!(ulm_engine_playlist_len(engine), 2);
            let duration = ulm_engine_playlist_duration(engine, 0);
            assert!(
                (duration - 0.2).abs() < 0.05,
                "expected probed duration, got {duration}"
            );

            let mut title = [0i8; 64];
            assert!(ulm_engine_title(engine, title.as_mut_ptr(), title.len()) > 0);
            assert!(ulm_engine_track_sample_rate(engine) > 0);

            assert_eq!(ulm_engine_set_volume(engine, 0.4), UlmStatus::UlmStatusOk);
            assert!((ulm_engine_volume(engine) - 0.4).abs() < 0.001);
            assert_eq!(
                ulm_engine_set_eq_band(engine, 0, 3.5),
                UlmStatus::UlmStatusOk
            );
            assert!((ulm_engine_eq_band(engine, 0) - 3.5).abs() < 0.01);
            assert_eq!(
                ulm_engine_set_replaygain(engine, UlmReplayGainMode::UlmReplayGainTrack),
                UlmStatus::UlmStatusOk
            );
            assert_eq!(
                ulm_engine_replaygain(engine),
                UlmReplayGainMode::UlmReplayGainTrack
            );
            assert_eq!(
                ulm_engine_set_gapless(engine, false),
                UlmStatus::UlmStatusOk
            );
            assert!(!ulm_engine_gapless(engine));
            assert_eq!(
                ulm_engine_playlist_play_index(engine, 1),
                UlmStatus::UlmStatusOk
            );
            assert_eq!(ulm_engine_playlist_current(engine), 1);
            assert_eq!(
                ulm_engine_playlist_remove(engine, 0),
                UlmStatus::UlmStatusOk
            );
            assert_eq!(ulm_engine_playlist_len(engine), 1);
            ulm_engine_destroy(engine);
        }
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn ffi_skin_tokens_and_render() {
        let skin_dir =
            std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../skins/ulm-studio");
        unsafe {
            let path = CString::new(skin_dir.to_str().unwrap()).unwrap();
            let skin = ulm_skin_load(path.as_ptr());
            assert!(!skin.is_null());
            let mut name = [0i8; 64];
            assert!(ulm_skin_name(skin, name.as_mut_ptr(), name.len()) > 0);
            assert_eq!(ulm_skin_kind(skin), 0);
            let mut rgb = [0u8; 3];
            assert!(ulm_skin_token_rgb(
                skin,
                UlmSkinToken::UlmSkinAccent,
                rgb.as_mut_ptr()
            ));
            assert_eq!(rgb, [0xD9, 0x4E, 0x1F]);

            let mut width = 0u32;
            let mut height = 0u32;
            let mut rgba = vec![0u8; 275 * 116 * 4];
            let written = ulm_skin_render(
                skin,
                UlmRenderTarget::UlmRenderMain,
                UlmScale::UlmScale1x,
                ptr::null(),
                ptr::null(),
                ptr::null(),
                ptr::null(),
                0,
                ptr::null(),
                0,
                ptr::null(),
                0,
                rgba.as_mut_ptr(),
                rgba.len(),
                &mut width,
                &mut height,
            );
            assert_eq!((width, height), (275, 116));
            assert_eq!(written, rgba.len());
            ulm_skin_destroy(skin);
        }
    }

    fn tempfile_dir() -> std::path::PathBuf {
        use std::sync::atomic::{AtomicU64, Ordering};
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "ulm-ffi-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let _ = std::fs::create_dir_all(&dir);
        dir
    }
}
