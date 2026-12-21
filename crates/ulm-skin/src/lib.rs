//! Skin engine for Ulm.
//!
//! Two sources feed one internal [`Skin`] model:
//! - classic `.wsz` archives the user supplies (never bundled)
//! - the original Ulm skin format described in `docs/original-skin-format.md`

#![deny(missing_docs)]
#![forbid(unsafe_code)]

mod canvas;
mod classic;
mod font;
mod model;
mod original;
mod render;

pub use classic::{parse_pledit_txt, parse_region_txt, parse_viscolor_txt, ClassicSkinError};
pub use model::{
    Palette, PlaylistColors, Rgb, Skin, SkinKind, SkinMeta, SpriteSheet, VisColors, MAIN_HEIGHT,
    MAIN_WIDTH,
};
pub use original::{load_original_skin, OriginalSkinError};
pub use render::{render_player, render_skin_to_dir, DemoState, RenderError, RenderTarget, Scale};

use std::path::Path;

/// Load a skin from a `.wsz` archive, an original `.ulmskin` zip, or a directory
/// that contains `skin.toml`.
pub fn load_skin(path: impl AsRef<Path>) -> Result<Skin, SkinError> {
    let path = path.as_ref();
    if path.is_dir() {
        if path.join("skin.toml").exists() {
            return original::load_original_skin(path).map_err(SkinError::from);
        }
        return classic::load_classic_dir(path).map_err(SkinError::from);
    }
    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    match ext.as_str() {
        "wsz" | "zip" => classic::load_wsz(path).map_err(SkinError::from),
        "ulmskin" => original::load_original_archive(path).map_err(SkinError::from),
        _ => {
            if path.join("skin.toml").exists() {
                original::load_original_skin(path).map_err(SkinError::from)
            } else {
                Err(SkinError::Unsupported(path.display().to_string()))
            }
        }
    }
}

/// Unified skin load error.
#[derive(Debug, thiserror::Error)]
pub enum SkinError {
    /// Classic parser failure.
    #[error(transparent)]
    Classic(#[from] ClassicSkinError),
    /// Original format failure.
    #[error(transparent)]
    Original(#[from] OriginalSkinError),
    /// Path is not a recognised skin.
    #[error("unsupported skin path: {0}")]
    Unsupported(String),
}
