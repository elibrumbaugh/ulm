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
 * Compact window to rasterise.
 */
enum UlmRenderTarget {
  /**
   * Main transport window.
   */
  UlmRenderMain = 0,
  /**
   * Equalizer.
   */
  UlmRenderEq = 1,
  /**
   * Playlist editor.
   */
  UlmRenderPlaylist = 2,
};
typedef int32_t UlmRenderTarget;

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
 * Integer scale for skin rasterisation.
 */
enum UlmScale {
  /**
   * Native pixels.
   */
  UlmScale1x = 1,
  /**
   * Double size, nearest neighbour.
   */
  UlmScale2x = 2,
};
typedef int32_t UlmScale;

/**
 * Palette / playlist / vis token identifiers.
 */
enum UlmSkinToken {
  /**
   * Window fill.
   */
  UlmSkinCanvas = 0,
  /**
   * Title strip and recessed controls.
   */
  UlmSkinPanel = 1,
  /**
   * Primary type.
   */
  UlmSkinInk = 2,
  /**
   * Secondary labels.
   */
  UlmSkinMuted = 3,
  /**
   * Hairlines.
   */
  UlmSkinLine = 4,
  /**
   * Play / active accent.
   */
  UlmSkinAccent = 5,
  /**
   * Meters and enabled toggles.
   */
  UlmSkinOk = 6,
  /**
   * Visualizer well.
   */
  UlmSkinVisBg = 7,
  /**
   * Playlist unselected text.
   */
  UlmSkinPlaylistNormal = 8,
  /**
   * Playlist current text.
   */
  UlmSkinPlaylistCurrent = 9,
  /**
   * Playlist background.
   */
  UlmSkinPlaylistBg = 10,
  /**
   * Playlist selected row.
   */
  UlmSkinPlaylistSelected = 11,
  /**
   * Outer window frame.
   */
  UlmSkinFrame = 12,
  /**
   * Tertiary labels.
   */
  UlmSkinTertiary = 13,
  /**
   * Matte key cap.
   */
  UlmSkinKey = 14,
  /**
   * Key hairline.
   */
  UlmSkinKeyLine = 15,
  /**
   * Pressed key cap.
   */
  UlmSkinPressed = 16,
  /**
   * Visualizer foreground.
   */
  UlmSkinVisFg = 17,
  /**
   * Warm amber indicator.
   */
  UlmSkinAmber = 18,
};
typedef int32_t UlmSkinToken;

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
 * Opaque analyzer handle used by companion audio taps.
 */
typedef struct UlmAnalyzer UlmAnalyzer;

/**
 * Opaque engine handle.
 */
typedef struct UlmEngine UlmEngine;

/**
 * Opaque loaded skin.
 */
typedef struct UlmSkin UlmSkin;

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

/**
 * Current volume in `0.0..=1.0`.
 */
float ulm_engine_volume(const struct UlmEngine *engine);

/**
 * Whether shuffle is on.
 */
bool ulm_engine_shuffle(const struct UlmEngine *engine);

/**
 * Current repeat mode.
 */
UlmRepeatMode ulm_engine_repeat(const struct UlmEngine *engine);

/**
 * Cycle Off → All → One → Off. Returns the new mode.
 */
UlmRepeatMode ulm_engine_cycle_repeat(struct UlmEngine *engine);

/**
 * Current ReplayGain mode.
 */
UlmReplayGainMode ulm_engine_replaygain(const struct UlmEngine *engine);

/**
 * Whether the equalizer is enabled.
 */
bool ulm_engine_eq_enabled(const struct UlmEngine *engine);

/**
 * Preamp in dB.
 */
float ulm_engine_preamp_db(const struct UlmEngine *engine);

/**
 * Gain of one EQ band in dB. Returns 0 if the band is out of range.
 */
float ulm_engine_eq_band(const struct UlmEngine *engine, uint32_t band);

/**
 * Enable or disable gapless hand-off.
 */
UlmStatus ulm_engine_set_gapless(struct UlmEngine *engine, bool enabled);

/**
 * Whether gapless hand-off is enabled.
 */
bool ulm_engine_gapless(const struct UlmEngine *engine);

/**
 * Whether a real output device is active.
 */
bool ulm_engine_device_active(const struct UlmEngine *engine);

/**
 * Mix sample rate in Hz.
 */
uint32_t ulm_engine_sample_rate(const struct UlmEngine *engine);

/**
 * Copy the current display title. Returns bytes written excluding NUL.
 */
uintptr_t ulm_engine_title(const struct UlmEngine *engine, char *out, uintptr_t cap);

/**
 * Copy the current artist tag, or empty. Returns bytes written excluding NUL.
 */
uintptr_t ulm_engine_artist(const struct UlmEngine *engine, char *out, uintptr_t cap);

/**
 * Copy the current codec name. Returns bytes written excluding NUL.
 */
uintptr_t ulm_engine_codec(const struct UlmEngine *engine, char *out, uintptr_t cap);

/**
 * Copy the current track path. Returns bytes written excluding NUL.
 */
uintptr_t ulm_engine_path(const struct UlmEngine *engine, char *out, uintptr_t cap);

/**
 * Source sample rate of the current track, or 0.
 */
uint32_t ulm_engine_track_sample_rate(const struct UlmEngine *engine);

/**
 * Channel count of the current track, or 0.
 */
uint32_t ulm_engine_track_channels(const struct UlmEngine *engine);

/**
 * Number of tracks in the queue.
 */
uintptr_t ulm_engine_playlist_len(const struct UlmEngine *engine);

/**
 * File-order index of the current track, or `-1`.
 */
int32_t ulm_engine_playlist_current(const struct UlmEngine *engine);

/**
 * Copy a queue entry title. Returns bytes written excluding NUL.
 */
uintptr_t ulm_engine_playlist_title(const struct UlmEngine *engine,
                                    uintptr_t index,
                                    char *out,
                                    uintptr_t cap);

/**
 * Copy a queue entry path. Returns bytes written excluding NUL.
 */
uintptr_t ulm_engine_playlist_path(const struct UlmEngine *engine,
                                   uintptr_t index,
                                   char *out,
                                   uintptr_t cap);

/**
 * Duration of a queue entry in seconds, or negative if unknown.
 */
double ulm_engine_playlist_duration(const struct UlmEngine *engine, uintptr_t index);

/**
 * Append an audio file or playlist to the queue.
 */
UlmStatus ulm_engine_playlist_add(struct UlmEngine *engine, const char *path);

/**
 * Remove a queue entry by file-order index.
 */
UlmStatus ulm_engine_playlist_remove(struct UlmEngine *engine, uintptr_t index);

/**
 * Clear the queue and stop.
 */
UlmStatus ulm_engine_playlist_clear(struct UlmEngine *engine);

/**
 * Select a queue entry and start playing it.
 */
UlmStatus ulm_engine_playlist_play_index(struct UlmEngine *engine, uintptr_t index);

/**
 * Write up to `count` oscilloscope samples in `-1.0..=1.0`. Returns the number written.
 */
uintptr_t ulm_engine_oscilloscope(struct UlmEngine *engine, float *out, uintptr_t count);

/**
 * Write 4 VU values: left RMS, right RMS, left peak, right peak in `0.0..=1.0`.
 */
uintptr_t ulm_engine_vu(struct UlmEngine *engine, float *out, uintptr_t count);

/**
 * Create a companion analyzer. Returns null on failure.
 */
struct UlmAnalyzer *ulm_analyzer_create(void);

/**
 * Destroy an analyzer created by [`ulm_analyzer_create`].
 */
void ulm_analyzer_destroy(struct UlmAnalyzer *analyzer);

/**
 * Push interleaved PCM. `channels` is typically 1 or 2.
 */
void ulm_analyzer_push(struct UlmAnalyzer *analyzer,
                       const float *samples,
                       uintptr_t frames,
                       uint32_t channels,
                       uint32_t sample_rate);

/**
 * Write up to `bands` spectrum bars in `0.0..=1.0`. Returns the number written.
 */
uintptr_t ulm_analyzer_spectrum(struct UlmAnalyzer *analyzer, float *out, uintptr_t bands);

/**
 * Write 4 VU values: left RMS, right RMS, left peak, right peak in `0.0..=1.0`.
 */
uintptr_t ulm_analyzer_vu(struct UlmAnalyzer *analyzer, float *out, uintptr_t count);

/**
 * Write up to `count` oscilloscope samples. Returns the number written.
 */
uintptr_t ulm_analyzer_oscilloscope(struct UlmAnalyzer *analyzer, float *out, uintptr_t count);

/**
 * Load a `.wsz`, `.ulmskin`, or directory containing `skin.toml`.
 *
 * Returns null on failure. Inspect no global error; callers should treat
 * null as "could not load".
 */
struct UlmSkin *ulm_skin_load(const char *path);

/**
 * Destroy a skin created by [`ulm_skin_load`].
 */
void ulm_skin_destroy(struct UlmSkin *skin);

/**
 * Last skin error, or null.
 */
const char *ulm_skin_last_error(const struct UlmSkin *skin);

/**
 * Copy the skin display name. Returns bytes written excluding NUL.
 */
uintptr_t ulm_skin_name(const struct UlmSkin *skin, char *out, uintptr_t cap);

/**
 * `0` original, `1` classic, `-1` if `skin` is null.
 */
int32_t ulm_skin_kind(const struct UlmSkin *skin);

/**
 * Write RGB for `token` into `out_rgb` (3 bytes). Returns false on failure.
 */
bool ulm_skin_token_rgb(const struct UlmSkin *skin, UlmSkinToken token, uint8_t *out_rgb);

/**
 * Write a visualizer colour (`index` 0..24) into `out_rgb`.
 */
bool ulm_skin_vis_rgb(const struct UlmSkin *skin, uint32_t index, uint8_t *out_rgb);

/**
 * Whether a classic sprite sheet is present (`main.bmp`, `cbuttons.bmp`, …).
 */
bool ulm_skin_has_sprite(const struct UlmSkin *skin, const char *name);

/**
 * Sprite width, or 0.
 */
uint32_t ulm_skin_sprite_width(const struct UlmSkin *skin, const char *name);

/**
 * Sprite height, or 0.
 */
uint32_t ulm_skin_sprite_height(const struct UlmSkin *skin, const char *name);

/**
 * Copy sprite RGBA into `out`. `cap` is the byte capacity. Returns bytes copied.
 */
uintptr_t ulm_skin_copy_sprite(const struct UlmSkin *skin,
                               const char *name,
                               uint8_t *out,
                               uintptr_t cap);

/**
 * Rasterise a compact window. Writes width/height and copies RGBA into `out`.
 *
 * `playlist_rows` is a newline-separated list of display titles.
 * Returns the number of RGBA bytes written, or 0 on failure.
 */
uintptr_t ulm_skin_render(const struct UlmSkin *skin,
                          UlmRenderTarget target,
                          UlmScale scale,
                          const char *title,
                          const char *elapsed,
                          const char *duration,
                          const float *spectrum,
                          uintptr_t spectrum_len,
                          const float *eq_db,
                          uintptr_t eq_len,
                          const char *playlist_rows,
                          uint32_t selected,
                          uint8_t *out,
                          uintptr_t cap,
                          uint32_t *out_width,
                          uint32_t *out_height);

#endif  /* ULM_H */
