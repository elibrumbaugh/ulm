//! Ulm Studio Bone and Charcoal, plus colours loaded from a user skin.

/// 8-bit RGB.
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
    /// Construct a colour.
    pub const fn new(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b }
    }

    /// `#RRGGBB`.
    pub const fn hex(value: u32) -> Self {
        Self {
            r: ((value >> 16) & 0xff) as u8,
            g: ((value >> 8) & 0xff) as u8,
            b: (value & 0xff) as u8,
        }
    }
}

/// Resolved chrome colours.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SkinPalette {
    /// Display name.
    pub name: String,
    /// Classic `.wsz` rather than Ulm Studio vector chrome.
    pub classic: bool,
    /// Window fill.
    pub canvas: Rgb,
    /// Recessed key deck.
    pub panel: Rgb,
    /// Primary ink.
    pub ink: Rgb,
    /// Secondary ink.
    pub muted: Rgb,
    /// Hairlines inside the face.
    pub line: Rgb,
    /// Play.
    pub accent: Rgb,
    /// Meters.
    pub ok: Rgb,
    /// Instrument aperture.
    pub vis_bg: Rgb,
    /// Playlist row text.
    pub playlist_normal: Rgb,
    /// Playing / selected row text.
    pub playlist_current: Rgb,
    /// Playlist well. Bone uses warm paper; Charcoal stays on the dark instrument.
    pub playlist_bg: Rgb,
    /// Selected row fill.
    pub playlist_selected: Rgb,
    /// Outer frame.
    pub frame: Rgb,
    /// Tertiary ink.
    pub tertiary: Rgb,
    /// Key cap.
    pub key: Rgb,
    /// Key hairline.
    pub key_line: Rgb,
    /// Pressed cap.
    pub pressed: Rgb,
    /// Visualizer bars.
    pub vis_fg: Rgb,
    /// Warm marker. Reserved; Play uses [`Self::accent`].
    pub amber: Rgb,
}

impl SkinPalette {
    /// Ulm Studio (Bone). Values match `skins/ulm-studio/skin.toml`.
    pub fn bone() -> Self {
        Self {
            name: "Ulm Studio".into(),
            classic: false,
            canvas: Rgb::hex(0xF3F1EC),
            panel: Rgb::hex(0xEAE7E0),
            ink: Rgb::hex(0x1A1A1A),
            muted: Rgb::hex(0x5C5953),
            line: Rgb::hex(0xD4CFC5),
            accent: Rgb::hex(0xD94E1F),
            ok: Rgb::hex(0x2F7D57),
            vis_bg: Rgb::hex(0x111111),
            playlist_normal: BonePlaylist::TITLE,
            playlist_current: BonePlaylist::TITLE,
            playlist_bg: BonePlaylist::WELL,
            playlist_selected: BonePlaylist::SELECTED,
            frame: Rgb::hex(0xC0BAB0),
            tertiary: Rgb::hex(0x6B6760),
            key: Rgb::hex(0xF7F5F0),
            key_line: Rgb::hex(0xC2BCB1),
            pressed: Rgb::hex(0xDBD6CC),
            vis_fg: Rgb::hex(0xE8E4DC),
            amber: Rgb::hex(0xD94E1F),
        }
    }

    /// Ulm Studio (Charcoal). Values match `skins/ulm-studio-dark/skin.toml`.
    pub fn charcoal() -> Self {
        Self {
            name: "Ulm Studio (Charcoal)".into(),
            classic: false,
            canvas: Rgb::hex(0x1A1A19),
            panel: Rgb::hex(0x141413),
            ink: Rgb::hex(0xF3F1EC),
            muted: Rgb::hex(0x9E9A92),
            line: Rgb::hex(0x2E2E2B),
            accent: Rgb::hex(0xD94E1F),
            ok: Rgb::hex(0x2F7D57),
            vis_bg: Rgb::hex(0x0C0C0B),
            playlist_normal: Rgb::hex(0x9E9A92),
            playlist_current: Rgb::hex(0xF3F1EC),
            playlist_bg: Rgb::hex(0x0C0C0B),
            playlist_selected: Rgb::hex(0x2A2A28),
            frame: Rgb::hex(0x2E2E2B),
            tertiary: Rgb::hex(0x6E6A63),
            key: Rgb::hex(0x262624),
            key_line: Rgb::hex(0x383835),
            pressed: Rgb::hex(0x1E1E1C),
            vis_fg: Rgb::hex(0xE8E4DC),
            amber: Rgb::hex(0xD94E1F),
        }
    }

    /// Ulm Studio (Bone) draws the playlist on warm paper. Charcoal does not.
    pub fn paper_playlist(&self) -> bool {
        !self.classic && self.name == "Ulm Studio"
    }
}

/// Bone playlist well. The time aperture stays on `vis_bg`.
pub struct BonePlaylist;

impl BonePlaylist {
    /// Recessed warm paper.
    pub const WELL: Rgb = Rgb::hex(0xEAE6DC);
    /// 1 px inner border.
    pub const BORDER: Rgb = Rgb::hex(0xD6D1C6);
    /// Track titles, and the playing row's duration.
    pub const TITLE: Rgb = Rgb::hex(0x1A1A18);
    /// Index numbers and idle durations.
    pub const META: Rgb = Rgb::hex(0x737069);
    /// Row hairlines.
    pub const RULE: Rgb = Rgb::hex(0xDDD8CE);
    /// Playing row fill.
    pub const PLAYING: Rgb = Rgb::hex(0xE2DDD1);
    /// Selected row fill.
    pub const SELECTED: Rgb = Rgb::hex(0xDCD7CB);
    /// Playing-row indicator.
    pub const MARK: Rgb = Rgb::hex(0xD9381E);
}

/// Read a skin directory, `.wsz`, or `.ulmskin` into chrome colours.
pub fn palette_from_skin(path: &std::path::Path) -> Option<SkinPalette> {
    let skin = ulm_skin::load_skin(path).ok()?;
    let p = &skin.palette;
    let pl = &skin.playlist;
    let classic = matches!(skin.kind, ulm_skin::SkinKind::Classic);
    Some(SkinPalette {
        name: if skin.meta.name.is_empty() {
            if classic {
                "User skin".into()
            } else {
                "Ulm Studio".into()
            }
        } else {
            skin.meta.name.clone()
        },
        classic,
        canvas: map(p.canvas),
        panel: map(p.panel),
        ink: map(p.ink),
        muted: map(p.muted),
        line: map(p.line),
        accent: map(p.accent),
        ok: map(p.ok),
        vis_bg: map(p.vis_bg),
        playlist_normal: map(pl.normal),
        playlist_current: map(pl.current),
        playlist_bg: map(pl.normal_bg),
        playlist_selected: map(pl.selected_bg),
        frame: map(p.frame),
        tertiary: map(p.tertiary),
        key: map(p.key),
        key_line: map(p.key_line),
        pressed: map(p.pressed),
        vis_fg: map(p.vis_fg),
        amber: map(p.amber),
    })
}

fn map(c: ulm_skin::Rgb) -> Rgb {
    Rgb::new(c.r, c.g, c.b)
}

/// Repo-relative Ulm Studio directory, when this crate is built from the workspace.
pub fn bundled_skin_dir(dark: bool) -> std::path::PathBuf {
    let name = if dark {
        "ulm-studio-dark"
    } else {
        "ulm-studio"
    };
    std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("skins")
        .join(name)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundled_studio_palettes_match_the_skin_files() {
        let bone = palette_from_skin(&bundled_skin_dir(false)).expect("bone skin");
        let dark = palette_from_skin(&bundled_skin_dir(true)).expect("charcoal skin");
        assert_eq!(bone.name, "Ulm Studio");
        assert_eq!(dark.name, "Ulm Studio (Charcoal)");
        assert_eq!(bone.canvas, SkinPalette::bone().canvas);
        assert_eq!(bone.accent, Rgb::hex(0xD94E1F));
        assert_eq!(bone.vis_bg, Rgb::hex(0x111111));
        assert_eq!(bone.playlist_bg, BonePlaylist::WELL);
        assert_eq!(bone.playlist_normal, BonePlaylist::TITLE);
        assert_eq!(bone.playlist_current, BonePlaylist::TITLE);
        assert_eq!(bone.playlist_selected, BonePlaylist::SELECTED);
        assert!(bone.paper_playlist());
        assert!(!dark.paper_playlist());
        assert_eq!(dark.playlist_bg, Rgb::hex(0x0C0C0B));
        assert_eq!(dark.playlist_normal, Rgb::hex(0x9E9A92));
        assert_eq!(dark.canvas, SkinPalette::charcoal().canvas);
        assert_eq!(dark.panel, SkinPalette::charcoal().panel);
        assert_eq!(dark.key, Rgb::hex(0x262624));
        assert!(!bone.classic && !dark.classic);
    }
}
