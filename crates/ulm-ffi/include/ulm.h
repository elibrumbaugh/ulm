#ifndef ULM_H
#define ULM_H

#pragma once

#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

/**
 * Transport state mirrored for C.
 */
enum UlmPlaybackState {
  /**
   * Stopped.
   */
  UlmPlaybackStopped = 0,
  /**
   * Playing.
   */
  UlmPlaybackPlaying = 1,
  /**
   * Paused.
   */
  UlmPlaybackPaused = 2,
};
typedef int32_t UlmPlaybackState;

/**
 * Repeat mode mirrored for C.
 */
enum UlmRepeatMode {
  /**
   * Stop at end of list.
   */
  UlmRepeatOff = 0,
  /**
   * Repeat current track.
   */
  UlmRepeatOne = 1,
  /**
   * Loop the list.
   */
  UlmRepeatAll = 2,
};
typedef int32_t UlmRepeatMode;

/**
 * ReplayGain mode mirrored for C.
 */
enum UlmReplayGainMode {
  /**
   * Disabled.
   */
  UlmReplayGainOff = 0,
  /**
   * Track gain.
   */
  UlmReplayGainTrack = 1,
  /**
   * Album gain.
   */
  UlmReplayGainAlbum = 2,
};
typedef int32_t UlmReplayGainMode;

/**
 * Status codes returned by fallible calls.
 */
enum UlmStatus {
  /**
   * Success.
   */
  UlmStatusOk = 0,
  /**
   * A required pointer was null.
   */
  UlmStatusNullPointer = 1,
  /**
   * Path was not valid UTF-8 or the file could not be opened.
   */
  UlmStatusInvalidPath = 2,
  /**
   * Decode or engine failure.
   */
  UlmStatusPlayback = 3,
  /**
   * Argument was out of range.
   */
  UlmStatusInvalidArgument = 4,
};
typedef int32_t UlmStatus;

/**
 * Opaque engine handle.
 */
typedef struct UlmEngine UlmEngine;

/**
 * Create an engine. Tries the default output device, then falls back to headless.
 */
struct UlmEngine *ulm_engine_create(void);

/**
 * Create a headless engine that never opens an audio device.
 */
struct UlmEngine *ulm_engine_create_headless(void);

/**
 * Destroy an engine created by [`ulm_engine_create`] or [`ulm_engine_create_headless`].
 */
void ulm_engine_destroy(struct UlmEngine *engine);

/**
 * Last error message, or null. Valid until the next call on this engine.
 */
const char *ulm_engine_last_error(const struct UlmEngine *engine);

/**
 * Load a single audio file.
 */
UlmStatus ulm_engine_load_file(struct UlmEngine *engine, const char *path);

/**
 * Load an m3u, m3u8, or pls playlist.
 */
UlmStatus ulm_engine_load_playlist(struct UlmEngine *engine, const char *path);

/**
 * Replace the queue with a single path and start playing.
 */
UlmStatus ulm_engine_play(struct UlmEngine *engine);

/**
 * Pause playback.
 */
UlmStatus ulm_engine_pause(struct UlmEngine *engine);

/**
 * Stop and rewind.
 */
UlmStatus ulm_engine_stop(struct UlmEngine *engine);

/**
 * Seek to `seconds` from the start of the current track.
 */
UlmStatus ulm_engine_seek_secs(struct UlmEngine *engine, double seconds);

/**
 * Skip to the next track.
 */
UlmStatus ulm_engine_next(struct UlmEngine *engine);

/**
 * Skip to the previous track.
 */
UlmStatus ulm_engine_previous(struct UlmEngine *engine);

/**
 * Current transport state.
 */
UlmPlaybackState ulm_engine_state(const struct UlmEngine *engine);

/**
 * Position in seconds.
 */
double ulm_engine_position_secs(const struct UlmEngine *engine);

/**
 * Duration in seconds, or negative if unknown.
 */
double ulm_engine_duration_secs(const struct UlmEngine *engine);

/**
 * Set volume in `0.0..=1.0`.
 */
UlmStatus ulm_engine_set_volume(struct UlmEngine *engine, float volume);

/**
 * Enable or disable the equalizer.
 */
UlmStatus ulm_engine_set_eq_enabled(struct UlmEngine *engine, bool enabled);

/**
 * Set preamp in dB.
 */
UlmStatus ulm_engine_set_preamp_db(struct UlmEngine *engine, float db);

/**
 * Set one EQ band in dB. `band` is `0..10`.
 */
UlmStatus ulm_engine_set_eq_band(struct UlmEngine *engine, uint32_t band, float db);

/**
 * Apply a factory preset by name.
 */
UlmStatus ulm_engine_apply_preset(struct UlmEngine *engine, const char *name);

/**
 * Set shuffle.
 */
UlmStatus ulm_engine_set_shuffle(struct UlmEngine *engine, bool shuffle);

/**
 * Set repeat mode.
 */
UlmStatus ulm_engine_set_repeat(struct UlmEngine *engine, UlmRepeatMode mode);

/**
 * Set ReplayGain mode.
 */
UlmStatus ulm_engine_set_replaygain(struct UlmEngine *engine, UlmReplayGainMode mode);

/**
 * Write up to `bands` spectrum values into `out`. Returns the number written.
 */
uintptr_t ulm_engine_spectrum(struct UlmEngine *engine, float *out, uintptr_t bands);

/**
 * Render `frames` of stereo audio into `out` (length `frames * 2`). Headless use.
 */
uintptr_t ulm_engine_render(struct UlmEngine *engine, float *out, uintptr_t frames);

#endif  /* ULM_H */
