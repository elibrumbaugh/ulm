//! Internal skin model shared by classic and original skins.

use std::collections::HashMap;

/// Classic main window width.
pub const MAIN_WIDTH: u32 = 275;
/// Classic main window height.
pub const MAIN_HEIGHT: u32 = 116;

/// 8-bit RGB colour.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rgb {
    /// Red.
    pub r: u8,
    /// Green.
    pub g: u8,
    /// Blue.
    pub b: u8,
}

impl Rgb {
    /// Construct from channels.
    pub const fn new(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b }
    }

    /// Parse `#RRGGBB` or `RRGGBB`.
    pub fn parse_hex(text: &str) -> Option<Self> {
        let t = text.trim().trim_start_matches('#');
        if t.len() != 6 {
            return None;
        }
        let n = u32::from_str_radix(t, 16).ok()?;
        Some(Self {
            r: ((n >> 16) & 0xff) as u8,
            g: ((n >> 8) & 0xff) as u8,
            b: (n & 0xff) as u8,
        })
    }

    /// Format as `#RRGGBB`.
    pub fn to_hex(self) -> String {
        format!("#{:02X}{:02X}{:02X}", self.r, self.g, self.b)
    }
}

/// Decoded sprite sheet, stored as RGBA8.
#[derive(Clone, Debug)]
pub struct SpriteSheet {
    /// Width in pixels.
    pub width: u32,
    /// Height in pixels.
    pub height: u32,
    /// Row-major RGBA pixels.
    pub rgba: Vec<u8>,
}

impl SpriteSheet {
    /// Solid colour sheet, used by tests and fallbacks.
    pub fn solid(width: u32, height: u32, color: Rgb) -> Self {
        let mut rgba = vec![0; (width * height * 4) as usize];
        for px in rgba.chunks_exact_mut(4) {
            px[0] = color.r;
            px[1] = color.g;
            px[2] = color.b;
            px[3] = 255;
        }
        Self {
            width,
            height,
            rgba,
        }
    }

    /// Sample a pixel, returning None outside the sheet.
    pub fn pixel(&self, x: u32, y: u32) -> Option<[u8; 4]> {
        if x >= self.width || y >= self.height {
            return None;
        }
        let i = ((y * self.width + x) * 4) as usize;
        Some([
            self.rgba[i],
            self.rgba[i + 1],
            self.rgba[i + 2],
            self.rgba[i + 3],
        ])
    }
}

/// Playlist editor colours from `pledit.txt` or the original format.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PlaylistColors {
    /// Unselected item text.
    pub normal: Rgb,
    /// Currently playing item text.
    pub current: Rgb,
    /// List background.
    pub normal_bg: Rgb,
    /// Selected row background.
    pub selected_bg: Rgb,
    /// Font name as declared by the skin. The renderer uses a bitmap face.
    pub font: String,
}

impl Default for PlaylistColors {
    fn default() -> Self {
        Self {
            normal: Rgb::new(0xC8, 0xC4, 0xBA),
            current: Rgb::new(0xF3, 0xF1, 0xEC),
            normal_bg: Rgb::new(0x14, 0x14, 0x14),
            selected_bg: Rgb::new(0x2A, 0x2A, 0x2A),
            font: "Ulm Sans".into(),
        }
    }
}

/// 24 visualizer colours, index 0 being the background.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VisColors {
    /// Colour table.
    pub colors: [Rgb; 24],
}

impl Default for VisColors {
    fn default() -> Self {
        let mut colors = [Rgb::new(0, 0, 0); 24];
        colors[0] = Rgb::new(0x14, 0x14, 0x14);
        colors[1] = Rgb::new(0x2A, 0x2A, 0x2A);
        for slot in colors.iter_mut().take(18).skip(2) {
            *slot = Rgb::new(0xE8, 0xE4, 0xDC);
        }
        for slot in colors.iter_mut().skip(18) {
            *slot = Rgb::new(0xC9, 0x93, 0x1B);
        }
        Self { colors }
    }
}

/// Original-skin palette. Classic skins fill this from vis/playlist colours
/// plus conservative defaults so the renderer always has tokens.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Palette {
    /// Window fill.
    pub canvas: Rgb,
    /// Recessed panel fill.
    pub panel: Rgb,
    /// Primary ink.
    pub ink: Rgb,
    /// Secondary ink.
    pub muted: Rgb,
    /// Hairline / border.
    pub line: Rgb,
    /// Play / active accent.
    pub accent: Rgb,
    /// Meter / success accent.
    pub ok: Rgb,
    /// Visualizer background.
    pub vis_bg: Rgb,
    /// Outer window frame.
    pub frame: Rgb,
    /// Tertiary labels.
    pub tertiary: Rgb,
    /// Matte key cap.
    pub key: Rgb,
    /// Key hairline.
    pub key_line: Rgb,
    /// Pressed key cap.
    pub pressed: Rgb,
    /// Visualizer foreground.
    pub vis_fg: Rgb,
    /// Warm amber indicator.
    pub amber: Rgb,
}

impl Default for Palette {
    fn default() -> Self {
        Self {
            canvas: Rgb::new(0xF3, 0xF1, 0xEC),
            panel: Rgb::new(0xEA, 0xE7, 0xE0),
            ink: Rgb::new(0x1A, 0x1A, 0x1A),
            muted: Rgb::new(0x5C, 0x59, 0x53),
            line: Rgb::new(0xD4, 0xCF, 0xC5),
            accent: Rgb::new(0xD9, 0x4E, 0x1F),
            ok: Rgb::new(0x2F, 0x7D, 0x57),
            vis_bg: Rgb::new(0x11, 0x11, 0x11),
            frame: Rgb::new(0xC0, 0xBA, 0xB0),
            tertiary: Rgb::new(0x6B, 0x67, 0x60),
            key: Rgb::new(0xF7, 0xF5, 0xF0),
            key_line: Rgb::new(0xC2, 0xBC, 0xB1),
            pressed: Rgb::new(0xDB, 0xD6, 0xCC),
            vis_fg: Rgb::new(0xE8, 0xE4, 0xDC),
            amber: Rgb::new(0xD9, 0x4E, 0x1F),
        }
    }
}

/// Skin identity.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SkinMeta {
    /// Display name.
    pub name: String,
    /// Author string.
    pub author: String,
    /// Format version or "classic".
    pub version: String,
}

/// Which loader produced the skin.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SkinKind {
    /// User-supplied classic archive.
    Classic,
    /// Original Ulm format.
    Original,
}

/// Window region polygon list from `region.txt`.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct RegionSet {
    /// Named regions, each a list of polygons of `(x, y)` points.
    pub regions: HashMap<String, Vec<Vec<(i32, i32)>>>,
}

/// Fully loaded skin.
#[derive(Clone, Debug)]
pub struct Skin {
    /// Metadata.
    pub meta: SkinMeta,
    /// Loader kind.
    pub kind: SkinKind,
    /// Design tokens.
    pub palette: Palette,
    /// Playlist colours.
    pub playlist: PlaylistColors,
    /// Visualizer colours.
    pub vis: VisColors,
    /// Optional window regions.
    pub regions: RegionSet,
    /// Sprite sheets keyed by lowercase filename (`main.bmp`).
    pub sprites: HashMap<String, SpriteSheet>,
}

impl Skin {
    /// Look up a sprite by filename, case-insensitive.
    pub fn sprite(&self, name: &str) -> Option<&SpriteSheet> {
        self.sprites.get(&name.to_ascii_lowercase())
    }
}
