//! Original Ulm skin format (`skin.toml` in a directory or `.ulmskin` zip).

use crate::model::{Palette, PlaylistColors, Rgb, Skin, SkinKind, SkinMeta, VisColors};
use serde::Deserialize;
use std::collections::HashMap;
use std::fs::File;
use std::io::Read;
use std::path::Path;
use zip::ZipArchive;

/// Original skin load failure.
#[derive(Debug, thiserror::Error)]
pub enum OriginalSkinError {
    /// Filesystem error.
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    /// TOML parse error.
    #[error("toml error: {0}")]
    Toml(#[from] toml::de::Error),
    /// ZIP error.
    #[error("zip error: {0}")]
    Zip(#[from] zip::result::ZipError),
    /// Semantic error.
    #[error("invalid original skin: {0}")]
    Invalid(String),
}

#[derive(Debug, Deserialize)]
struct SkinFile {
    format: Option<String>,
    version: Option<String>,
    meta: MetaFile,
    palette: PaletteFile,
    playlist: Option<PlaylistFile>,
}

#[derive(Debug, Deserialize)]
struct MetaFile {
    name: String,
    author: Option<String>,
}

#[derive(Debug, Deserialize)]
struct PaletteFile {
    canvas: String,
    panel: String,
    ink: String,
    muted: String,
    line: String,
    accent: String,
    ok: String,
    vis_bg: String,
    frame: Option<String>,
    tertiary: Option<String>,
    key: Option<String>,
    key_line: Option<String>,
    pressed: Option<String>,
    vis_fg: Option<String>,
    amber: Option<String>,
}

#[derive(Debug, Deserialize)]
struct PlaylistFile {
    normal: Option<String>,
    current: Option<String>,
    normal_bg: Option<String>,
    selected_bg: Option<String>,
    font: Option<String>,
}

/// Load an original skin directory containing `skin.toml`.
pub fn load_original_skin(path: &Path) -> Result<Skin, OriginalSkinError> {
    let text = std::fs::read_to_string(path.join("skin.toml"))?;
    skin_from_toml(&text)
}

/// Load an original `.ulmskin` zip.
pub fn load_original_archive(path: &Path) -> Result<Skin, OriginalSkinError> {
    let file = File::open(path)?;
    let mut archive = ZipArchive::new(file)?;
    let mut toml_text = None;
    for i in 0..archive.len() {
        let mut entry = archive.by_index(i)?;
        let name = entry
            .name()
            .rsplit(['/', '\\'])
            .next()
            .unwrap_or("")
            .to_ascii_lowercase();
        if name == "skin.toml" {
            let mut buf = String::new();
            entry.read_to_string(&mut buf)?;
            toml_text = Some(buf);
            break;
        }
    }
    let text = toml_text.ok_or_else(|| OriginalSkinError::Invalid("missing skin.toml".into()))?;
    skin_from_toml(&text)
}

/// Parse original skin TOML.
pub fn skin_from_toml(text: &str) -> Result<Skin, OriginalSkinError> {
    let file: SkinFile = toml::from_str(text)?;
    if let Some(fmt) = &file.format {
        if fmt != "ulm-skin" {
            return Err(OriginalSkinError::Invalid(format!("unknown format {fmt}")));
        }
    }
    let mut palette = Palette {
        canvas: hex("canvas", &file.palette.canvas)?,
        panel: hex("panel", &file.palette.panel)?,
        ink: hex("ink", &file.palette.ink)?,
        muted: hex("muted", &file.palette.muted)?,
        line: hex("line", &file.palette.line)?,
        accent: hex("accent", &file.palette.accent)?,
        ok: hex("ok", &file.palette.ok)?,
        vis_bg: hex("vis_bg", &file.palette.vis_bg)?,
        ..Palette::default()
    };
    palette.frame = optional_hex("frame", file.palette.frame.as_deref(), palette.line)?;
    palette.tertiary = optional_hex("tertiary", file.palette.tertiary.as_deref(), palette.muted)?;
    palette.key = optional_hex("key", file.palette.key.as_deref(), palette.panel)?;
    palette.key_line = optional_hex("key_line", file.palette.key_line.as_deref(), palette.line)?;
    palette.pressed = optional_hex("pressed", file.palette.pressed.as_deref(), palette.panel)?;
    palette.vis_fg = optional_hex("vis_fg", file.palette.vis_fg.as_deref(), palette.canvas)?;
    palette.amber = optional_hex("amber", file.palette.amber.as_deref(), palette.accent)?;
    let mut playlist = PlaylistColors::default();
    if let Some(p) = file.playlist {
        if let Some(v) = p.normal {
            playlist.normal = hex("playlist.normal", &v)?;
        }
        if let Some(v) = p.current {
            playlist.current = hex("playlist.current", &v)?;
        }
        if let Some(v) = p.normal_bg {
            playlist.normal_bg = hex("playlist.normal_bg", &v)?;
        }
        if let Some(v) = p.selected_bg {
            playlist.selected_bg = hex("playlist.selected_bg", &v)?;
        }
        if let Some(v) = p.font {
            playlist.font = v;
        }
    }
    let mut vis = VisColors::default();
    vis.colors[0] = palette.vis_bg;
    vis.colors[1] = palette.muted;
    for slot in vis.colors.iter_mut().take(18).skip(2) {
        *slot = palette.vis_fg;
    }
    for slot in vis.colors.iter_mut().skip(18) {
        *slot = palette.amber;
    }

    Ok(Skin {
        meta: SkinMeta {
            name: file.meta.name,
            author: file.meta.author.unwrap_or_default(),
            version: file.version.unwrap_or_else(|| "0.1".into()),
        },
        kind: SkinKind::Original,
        palette,
        playlist,
        vis,
        regions: Default::default(),
        sprites: HashMap::new(),
    })
}

fn hex(field: &str, value: &str) -> Result<Rgb, OriginalSkinError> {
    Rgb::parse_hex(value)
        .ok_or_else(|| OriginalSkinError::Invalid(format!("{field} is not #RRGGBB")))
}

fn optional_hex(field: &str, value: Option<&str>, fallback: Rgb) -> Result<Rgb, OriginalSkinError> {
    match value {
        Some(value) => hex(field, value),
        None => Ok(fallback),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_minimal_toml() {
        let text = r##"
format = "ulm-skin"
version = "0.1"
[meta]
name = "Test"
author = "Ulm"
[palette]
canvas = "#C8C3B8"
panel = "#B7B2A8"
ink = "#2A2926"
muted = "#6B675F"
line = "#9C978D"
accent = "#D9782E"
ok = "#3D8A58"
vis_bg = "#242320"
"##;
        let skin = skin_from_toml(text).unwrap();
        assert_eq!(skin.meta.name, "Test");
        assert_eq!(skin.kind, SkinKind::Original);
        assert_eq!(skin.palette.accent, Rgb::new(0xD9, 0x78, 0x2E));
    }
}
