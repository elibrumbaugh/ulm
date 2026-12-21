//! Skin load, tokens, sprites, and window rasterisation for native shells.

use crate::copy_str;
use std::ffi::c_char;
use std::path::Path;
use std::ptr;
use ulm_skin::{load_skin, DemoState, Palette, RenderTarget, Rgb, Scale, Skin, SkinKind};

/// Opaque loaded skin.
pub struct UlmSkin {
    inner: Skin,
    last_error: Option<std::ffi::CString>,
}

/// Palette / playlist / vis token identifiers.
#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UlmSkinToken {
    /// Window fill.
    UlmSkinCanvas = 0,
    /// Title strip and recessed controls.
    UlmSkinPanel = 1,
    /// Primary type.
    UlmSkinInk = 2,
    /// Secondary labels.
    UlmSkinMuted = 3,
    /// Hairlines.
    UlmSkinLine = 4,
    /// Play / active accent.
    UlmSkinAccent = 5,
    /// Meters and enabled toggles.
    UlmSkinOk = 6,
    /// Visualizer well.
    UlmSkinVisBg = 7,
    /// Playlist unselected text.
    UlmSkinPlaylistNormal = 8,
    /// Playlist current text.
    UlmSkinPlaylistCurrent = 9,
    /// Playlist background.
    UlmSkinPlaylistBg = 10,
    /// Playlist selected row.
    UlmSkinPlaylistSelected = 11,
    /// Outer window frame.
    UlmSkinFrame = 12,
    /// Tertiary labels.
    UlmSkinTertiary = 13,
    /// Matte key cap.
    UlmSkinKey = 14,
    /// Key hairline.
    UlmSkinKeyLine = 15,
    /// Pressed key cap.
    UlmSkinPressed = 16,
    /// Visualizer foreground.
    UlmSkinVisFg = 17,
    /// Warm amber indicator.
    UlmSkinAmber = 18,
}

/// Compact window to rasterise.
#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UlmRenderTarget {
    /// Main transport window.
    UlmRenderMain = 0,
    /// Equalizer.
    UlmRenderEq = 1,
    /// Playlist editor.
    UlmRenderPlaylist = 2,
}

/// Integer scale for skin rasterisation.
#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UlmScale {
    /// Native pixels.
    UlmScale1x = 1,
    /// Double size, nearest neighbour.
    UlmScale2x = 2,
}

/// Load a `.wsz`, `.ulmskin`, or directory containing `skin.toml`.
///
/// Returns null on failure. Inspect no global error; callers should treat
/// null as "could not load".
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_load(path: *const c_char) -> *mut UlmSkin {
    let Some(path) = crate::cstr_to_str(path) else {
        return ptr::null_mut();
    };
    match load_skin(Path::new(path)) {
        Ok(inner) => Box::into_raw(Box::new(UlmSkin {
            inner,
            last_error: None,
        })),
        Err(_) => ptr::null_mut(),
    }
}

/// Destroy a skin created by [`ulm_skin_load`].
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_destroy(skin: *mut UlmSkin) {
    if !skin.is_null() {
        drop(Box::from_raw(skin));
    }
}

/// Last skin error, or null.
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_last_error(skin: *const UlmSkin) -> *const c_char {
    match skin.as_ref() {
        Some(s) => s
            .last_error
            .as_ref()
            .map(|m| m.as_ptr())
            .unwrap_or(ptr::null()),
        None => ptr::null(),
    }
}

/// Copy the skin display name. Returns bytes written excluding NUL.
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_name(
    skin: *const UlmSkin,
    out: *mut c_char,
    cap: usize,
) -> usize {
    match skin.as_ref() {
        Some(s) => copy_str(&s.inner.meta.name, out, cap),
        None => 0,
    }
}

/// `0` original, `1` classic, `-1` if `skin` is null.
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_kind(skin: *const UlmSkin) -> i32 {
    match skin.as_ref().map(|s| s.inner.kind) {
        Some(SkinKind::Original) => 0,
        Some(SkinKind::Classic) => 1,
        None => -1,
    }
}

/// Write RGB for `token` into `out_rgb` (3 bytes). Returns false on failure.
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_token_rgb(
    skin: *const UlmSkin,
    token: UlmSkinToken,
    out_rgb: *mut u8,
) -> bool {
    let Some(skin) = skin.as_ref() else {
        return false;
    };
    if out_rgb.is_null() {
        return false;
    }
    let rgb = token_rgb(&skin.inner, token);
    ptr::copy_nonoverlapping([rgb.r, rgb.g, rgb.b].as_ptr(), out_rgb, 3);
    true
}

/// Write a visualizer colour (`index` 0..24) into `out_rgb`.
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_vis_rgb(
    skin: *const UlmSkin,
    index: u32,
    out_rgb: *mut u8,
) -> bool {
    let Some(skin) = skin.as_ref() else {
        return false;
    };
    if out_rgb.is_null() || index >= 24 {
        return false;
    }
    let rgb = skin.inner.vis.colors[index as usize];
    ptr::copy_nonoverlapping([rgb.r, rgb.g, rgb.b].as_ptr(), out_rgb, 3);
    true
}

/// Whether a classic sprite sheet is present (`main.bmp`, `cbuttons.bmp`, …).
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_has_sprite(skin: *const UlmSkin, name: *const c_char) -> bool {
    let Some(skin) = skin.as_ref() else {
        return false;
    };
    let Some(name) = crate::cstr_to_str(name) else {
        return false;
    };
    skin.inner.sprite(name).is_some()
}

/// Sprite width, or 0.
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_sprite_width(skin: *const UlmSkin, name: *const c_char) -> u32 {
    sprite(skin, name).map(|s| s.width).unwrap_or(0)
}

/// Sprite height, or 0.
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_sprite_height(skin: *const UlmSkin, name: *const c_char) -> u32 {
    sprite(skin, name).map(|s| s.height).unwrap_or(0)
}

/// Copy sprite RGBA into `out`. `cap` is the byte capacity. Returns bytes copied.
#[no_mangle]
pub unsafe extern "C" fn ulm_skin_copy_sprite(
    skin: *const UlmSkin,
    name: *const c_char,
    out: *mut u8,
    cap: usize,
) -> usize {
    let Some(sheet) = sprite(skin, name) else {
        return 0;
    };
    if out.is_null() || cap == 0 {
        return 0;
    }
    let n = sheet.rgba.len().min(cap);
    ptr::copy_nonoverlapping(sheet.rgba.as_ptr(), out, n);
    n
}

/// Rasterise a compact window. Writes width/height and copies RGBA into `out`.
///
/// `playlist_rows` is a newline-separated list of display titles.
/// Returns the number of RGBA bytes written, or 0 on failure.
#[no_mangle]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn ulm_skin_render(
    skin: *const UlmSkin,
    target: UlmRenderTarget,
    scale: UlmScale,
    title: *const c_char,
    elapsed: *const c_char,
    duration: *const c_char,
    spectrum: *const f32,
    spectrum_len: usize,
    eq_db: *const f32,
    eq_len: usize,
    playlist_rows: *const c_char,
    selected: u32,
    out: *mut u8,
    cap: usize,
    out_width: *mut u32,
    out_height: *mut u32,
) -> usize {
    let Some(skin) = skin.as_ref() else {
        return 0;
    };
    let mut demo = DemoState::default();
    if let Some(title) = crate::cstr_to_str(title) {
        demo.title = title.to_string();
    }
    if let Some(elapsed) = crate::cstr_to_str(elapsed) {
        demo.elapsed = elapsed.to_string();
    }
    if let Some(duration) = crate::cstr_to_str(duration) {
        demo.duration = duration.to_string();
    }
    if !spectrum.is_null() && spectrum_len > 0 {
        demo.spectrum = std::slice::from_raw_parts(spectrum, spectrum_len).to_vec();
    }
    if !eq_db.is_null() && eq_len > 0 {
        let slice = std::slice::from_raw_parts(eq_db, eq_len.min(10));
        for (i, value) in slice.iter().enumerate() {
            demo.eq_db[i] = *value;
        }
    }
    if let Some(rows) = crate::cstr_to_str(playlist_rows) {
        demo.playlist = rows
            .split('\n')
            .filter(|row| !row.is_empty())
            .map(|row| row.to_string())
            .collect();
    }
    demo.selected = selected as usize;

    let target = match target {
        UlmRenderTarget::UlmRenderMain => RenderTarget::Main,
        UlmRenderTarget::UlmRenderEq => RenderTarget::Eq,
        UlmRenderTarget::UlmRenderPlaylist => RenderTarget::Playlist,
    };
    let scale = match scale {
        UlmScale::UlmScale2x => Scale::X2,
        UlmScale::UlmScale1x => Scale::X1,
    };
    let canvas = ulm_skin::render_player(&skin.inner, target, scale, &demo);
    if !out_width.is_null() {
        *out_width = canvas.width;
    }
    if !out_height.is_null() {
        *out_height = canvas.height;
    }
    if out.is_null() || cap == 0 {
        return 0;
    }
    let n = canvas.rgba.len().min(cap);
    ptr::copy_nonoverlapping(canvas.rgba.as_ptr(), out, n);
    n
}

fn token_rgb(skin: &Skin, token: UlmSkinToken) -> Rgb {
    let p: &Palette = &skin.palette;
    match token {
        UlmSkinToken::UlmSkinCanvas => p.canvas,
        UlmSkinToken::UlmSkinPanel => p.panel,
        UlmSkinToken::UlmSkinInk => p.ink,
        UlmSkinToken::UlmSkinMuted => p.muted,
        UlmSkinToken::UlmSkinLine => p.line,
        UlmSkinToken::UlmSkinAccent => p.accent,
        UlmSkinToken::UlmSkinOk => p.ok,
        UlmSkinToken::UlmSkinVisBg => p.vis_bg,
        UlmSkinToken::UlmSkinPlaylistNormal => skin.playlist.normal,
        UlmSkinToken::UlmSkinPlaylistCurrent => skin.playlist.current,
        UlmSkinToken::UlmSkinPlaylistBg => skin.playlist.normal_bg,
        UlmSkinToken::UlmSkinPlaylistSelected => skin.playlist.selected_bg,
        UlmSkinToken::UlmSkinFrame => p.frame,
        UlmSkinToken::UlmSkinTertiary => p.tertiary,
        UlmSkinToken::UlmSkinKey => p.key,
        UlmSkinToken::UlmSkinKeyLine => p.key_line,
        UlmSkinToken::UlmSkinPressed => p.pressed,
        UlmSkinToken::UlmSkinVisFg => p.vis_fg,
        UlmSkinToken::UlmSkinAmber => p.amber,
    }
}

unsafe fn sprite<'a>(
    skin: *const UlmSkin,
    name: *const c_char,
) -> Option<&'a ulm_skin::SpriteSheet> {
    let skin = skin.as_ref()?;
    let name = crate::cstr_to_str(name)?;
    skin.inner.sprite(name)
}
