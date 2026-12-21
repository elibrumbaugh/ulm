//! C ABI for the Ulm core. Native AppKit and Win32 shells link this crate
//! and include `include/ulm.h`.
//!
//! Every function that takes an engine pointer is a no-op or returns an
//! error when the pointer is null. Strings are UTF-8 and NUL-terminated.

#![allow(clippy::missing_safety_doc)]

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::ptr;
use ulm_audio::{Engine, PlaybackState, ReplayGainMode};
use ulm_dsp::BAND_COUNT;
use ulm_playlist::{load_playlist_file, RepeatMode};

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

fn cstr_to_str<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }.to_str().ok()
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

    fn tempfile_dir() -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("ulm-ffi-{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        dir
    }
}
