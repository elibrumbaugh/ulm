//! Headless renderer for the main, EQ, and playlist windows.

use crate::canvas::Canvas;
use crate::font::text_width;
use crate::model::{Rgb, Skin, SkinKind, MAIN_HEIGHT, MAIN_WIDTH};
use std::fs;
use std::path::Path;

/// Which compact window to draw.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RenderTarget {
    /// Main transport window, 275×116.
    Main,
    /// Equalizer window, 275×116.
    Eq,
    /// Playlist editor, 275×116.
    Playlist,
}

/// Integer scale factor.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scale {
    /// Native pixels.
    X1,
    /// Double size, nearest neighbour.
    X2,
}

impl Scale {
    fn factor(self) -> u32 {
        match self {
            Scale::X1 => 1,
            Scale::X2 => 2,
        }
    }
}

/// Render failure.
#[derive(Debug, thiserror::Error)]
pub enum RenderError {
    /// I/O error writing PNGs.
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    /// PNG encode error.
    #[error("png error: {0}")]
    Image(#[from] image::ImageError),
}

/// Demo state painted into proof renders. Not live playback.
#[derive(Clone, Debug)]
pub struct DemoState {
    /// Track title.
    pub title: String,
    /// Elapsed time label.
    pub elapsed: String,
    /// Duration label.
    pub duration: String,
    /// Spectrum bars 0..=1.
    pub spectrum: Vec<f32>,
    /// EQ band positions -12..=12.
    pub eq_db: [f32; 10],
    /// Playlist rows.
    pub playlist: Vec<String>,
    /// Selected playlist row.
    pub selected: usize,
}

impl Default for DemoState {
    fn default() -> Self {
        Self {
            title: "STUDY NO. 4  -  ULM ENSEMBLE".into(),
            elapsed: "01:12".into(),
            duration: "03:48".into(),
            spectrum: vec![
                0.22, 0.41, 0.63, 0.55, 0.78, 0.48, 0.36, 0.70, 0.52, 0.33, 0.61, 0.44, 0.29, 0.50,
                0.38, 0.25, 0.18, 0.12, 0.08,
            ],
            eq_db: [3.0, 2.0, 0.5, -1.0, -2.0, 0.0, 1.5, 3.0, 3.5, 4.0],
            playlist: vec![
                "1. STUDY NO. 4".into(),
                "2. GRID AND MEASURE".into(),
                "3. WARM GREY".into(),
                "4. TEN BANDS".into(),
                "5. SHADE MODE".into(),
            ],
            selected: 0,
        }
    }
}

/// Render one window at 1×, then integer-scale.
pub fn render_player(skin: &Skin, target: RenderTarget, scale: Scale, demo: &DemoState) -> Canvas {
    let canvas = match skin.kind {
        SkinKind::Original => render_original(skin, target, demo),
        SkinKind::Classic => render_classic(skin, target, demo),
    };
    canvas.scale(scale.factor())
}

/// Render main, EQ, and playlist at 1× and 2× into `out_dir`.
pub fn render_skin_to_dir(skin: &Skin, out_dir: &Path) -> Result<Vec<String>, RenderError> {
    fs::create_dir_all(out_dir)?;
    let demo = DemoState::default();
    let mut written = Vec::new();
    for (target, stem) in [
        (RenderTarget::Main, "main"),
        (RenderTarget::Eq, "eq"),
        (RenderTarget::Playlist, "playlist"),
    ] {
        for (scale, suffix) in [(Scale::X1, "1x"), (Scale::X2, "2x")] {
            let canvas = render_player(skin, target, scale, &demo);
            let name = format!("{stem}-{suffix}.png");
            let path = out_dir.join(&name);
            fs::write(&path, canvas.to_png()?)?;
            written.push(path.display().to_string());
        }
    }
    Ok(written)
}

fn render_original(skin: &Skin, target: RenderTarget, demo: &DemoState) -> Canvas {
    match target {
        RenderTarget::Main => draw_original_main(skin, demo),
        RenderTarget::Eq => draw_original_eq(skin, demo),
        RenderTarget::Playlist => draw_original_playlist(skin, demo),
    }
}

fn draw_original_main(skin: &Skin, demo: &DemoState) -> Canvas {
    let p = &skin.palette;
    let mut c = Canvas::new(MAIN_WIDTH, MAIN_HEIGHT, p.canvas);
    c.stroke_rect(0, 0, MAIN_WIDTH as i32, MAIN_HEIGHT as i32, p.frame);
    c.hline(1, 14, 273, p.line);
    c.text(8, 4, "ULM", p.tertiary);
    for row in 0..2 {
        for col in 0..14 {
            c.put(168 + col * 3, 5 + row * 3, p.line);
        }
    }
    draw_key(&mut c, 241, 3, 12, 9, "-", false, false, p);
    draw_key(&mut c, 255, 3, 12, 9, "X", false, false, p);

    c.fill_round_rect(8, 18, 259, 36, p.vis_bg);
    c.stroke_round_rect(8, 18, 259, 36, p.frame);
    c.text(16, 21, &demo.elapsed, p.vis_fg);
    c.text(52, 23, &format!("/ {}", demo.duration), p.tertiary);
    draw_spectrum(&mut c, 16, 38, 92, 12, demo, p.vis_fg, p.accent);
    c.text(116, 22, &clip_text(&demo.title, 24), p.vis_fg);
    c.text(116, 36, "LOCAL LOSSLESS", p.tertiary);

    c.fill_rect(8, 63, 259, 2, p.line);
    c.fill_rect(8, 63, 92, 2, p.ink);
    for mark in [8, 72, 137, 201, 266] {
        c.vline(mark, 66, 2, p.line);
    }
    c.fill_round_rect(96, 60, 6, 10, p.key);
    c.stroke_round_rect(96, 60, 6, 10, p.key_line);
    c.vline(99, 62, 6, p.accent);

    c.fill_rect(1, 73, 273, 42, p.panel);
    c.hline(1, 73, 273, p.line);
    draw_transport_button(&mut c, 8, 77, TransportIcon::Prev, false, p);
    draw_transport_button(&mut c, 36, 77, TransportIcon::Play, true, p);
    draw_transport_button(&mut c, 64, 77, TransportIcon::Pause, false, p);
    draw_transport_button(&mut c, 92, 77, TransportIcon::Stop, false, p);
    draw_transport_button(&mut c, 120, 77, TransportIcon::Next, false, p);

    c.text(156, 76, "VOL", p.tertiary);
    c.text(250, 76, "78", p.tertiary);
    c.fill_rect(156, 88, 111, 2, p.line);
    c.fill_rect(156, 88, 86, 2, p.ink);
    c.fill_round_rect(238, 85, 5, 9, p.key);
    c.stroke_round_rect(238, 85, 5, 9, p.key_line);

    draw_key(&mut c, 8, 97, 32, 13, "EQ", true, false, p);
    draw_key(&mut c, 44, 97, 32, 13, "PL", true, false, p);
    draw_key(&mut c, 80, 97, 32, 13, "SHF", false, false, p);
    draw_key(&mut c, 116, 97, 32, 13, "RPT", false, false, p);
    draw_key(&mut c, 223, 97, 44, 13, "OPEN", false, false, p);
    c
}

fn draw_original_eq(skin: &Skin, demo: &DemoState) -> Canvas {
    let p = &skin.palette;
    let mut c = Canvas::new(MAIN_WIDTH, MAIN_HEIGHT, p.canvas);
    c.stroke_rect(0, 0, MAIN_WIDTH as i32, MAIN_HEIGHT as i32, p.frame);
    c.fill_rect(1, 1, 273, 13, p.panel);
    c.hline(1, 14, 273, p.line);
    c.text(8, 4, "EQUALIZER", p.tertiary);
    draw_toggle(&mut c, 156, 3, "ON", true, p);
    draw_key(&mut c, 178, 3, 42, 9, "PRESET", false, false, p);
    draw_key(&mut c, 238, 3, 14, 9, "-", false, false, p);
    draw_key(&mut c, 254, 3, 14, 9, "X", false, false, p);

    let labels = [
        "PRE", "60", "170", "310", "600", "1K", "3K", "6K", "12K", "14K", "16K",
    ];
    let values = {
        let mut v = [0.0f32; 11];
        v[0] = -1.0;
        v[1..].copy_from_slice(&demo.eq_db);
        v
    };
    c.text(2, 20, "+12", p.tertiary);
    c.text(6, 50, "0", p.tertiary);
    c.text(2, 80, "-12", p.tertiary);
    c.hline(28, 54, 239, p.line);
    draw_eq_curve(&mut c, &values, p);
    for (i, label) in labels.iter().enumerate() {
        let x = 28 + i as i32 * 21;
        draw_slider(&mut c, x, 22, 64, values[i], i == 0, p);
        let tw = text_width(label) as i32;
        c.text(x + (14 - tw) / 2, 96, label, p.muted);
    }
    c
}

fn draw_original_playlist(skin: &Skin, demo: &DemoState) -> Canvas {
    let p = &skin.palette;
    let pl = &skin.playlist;
    let mut c = Canvas::new(MAIN_WIDTH, MAIN_HEIGHT, p.canvas);
    c.stroke_rect(0, 0, MAIN_WIDTH as i32, MAIN_HEIGHT as i32, p.frame);
    c.fill_rect(1, 1, 273, 13, p.panel);
    c.hline(1, 14, 273, p.line);
    c.text(8, 4, "PLAYLIST", p.tertiary);
    c.text(168, 4, "5 ITEMS", p.muted);
    draw_key(&mut c, 238, 3, 14, 9, "-", false, false, p);
    draw_key(&mut c, 254, 3, 14, 9, "X", false, false, p);

    c.fill_round_rect(8, 18, 259, 70, pl.normal_bg);
    c.stroke_round_rect(8, 18, 259, 70, p.frame);
    for (i, row) in demo.playlist.iter().enumerate() {
        let y = 20 + i as i32 * 13;
        if i == demo.selected {
            c.fill_rect(10, y, 255, 12, pl.selected_bg);
            c.fill_rect(10, y + 1, 2, 10, p.accent);
            c.text(16, y + 2, row, pl.current);
        } else {
            c.text(16, y + 2, row, pl.normal);
        }
        let duration = ["00:12", "03:42", "03:18", "02:25", "01:27"][i.min(4)];
        let dw = text_width(duration) as i32;
        c.text(259 - dw, y + 2, duration, p.tertiary);
    }

    c.fill_rect(1, 92, 273, 23, p.panel);
    c.hline(1, 92, 273, p.line);
    draw_key(&mut c, 8, 98, 32, 13, "ADD", false, false, p);
    draw_key(&mut c, 44, 98, 32, 13, "REM", false, false, p);
    draw_key(&mut c, 80, 98, 32, 13, "CLR", false, false, p);
    c.text(232, 100, "03:48", p.ink);
    c
}

fn render_classic(skin: &Skin, target: RenderTarget, demo: &DemoState) -> Canvas {
    let p = &skin.palette;
    let mut c = Canvas::new(MAIN_WIDTH, MAIN_HEIGHT, p.canvas);
    match target {
        RenderTarget::Main => {
            if let Some(main) = skin.sprite("main.bmp") {
                c.blit(
                    main,
                    0,
                    0,
                    MAIN_WIDTH.min(main.width),
                    MAIN_HEIGHT.min(main.height),
                    0,
                    0,
                );
            }
            if let Some(buttons) = skin.sprite("cbuttons.bmp") {
                let bw = 23.min(buttons.width);
                let bh = 18.min(buttons.height);
                for i in 0..5 {
                    c.blit(buttons, i * bw, 0, bw, bh, 16 + i as i32 * 23, 88);
                }
            }
            if let Some(title) = skin.sprite("titlebar.bmp") {
                c.blit(
                    title,
                    27,
                    0,
                    275.min(title.width.saturating_sub(27)),
                    14.min(title.height),
                    0,
                    0,
                );
            }
            // Time from numbers.bmp if present.
            if let Some(nums) = skin.sprite("numbers.bmp") {
                draw_classic_time(&mut c, nums, 48, 26, &demo.elapsed);
            } else {
                c.text(48, 26, &demo.elapsed, p.ok);
            }
            c.fill_rect(24, 43, 76, 16, skin.vis.colors[0]);
            draw_spectrum(
                &mut c,
                24,
                43,
                76,
                16,
                demo,
                skin.vis.colors[18],
                skin.vis.colors[23],
            );
        }
        RenderTarget::Eq => {
            if let Some(eq) = skin.sprite("eqmain.bmp") {
                c.blit(
                    eq,
                    0,
                    0,
                    MAIN_WIDTH.min(eq.width),
                    MAIN_HEIGHT.min(eq.height),
                    0,
                    0,
                );
            } else {
                c.fill(p.panel);
            }
            for (i, db) in demo.eq_db.iter().enumerate() {
                draw_slider(&mut c, 78 + i as i32 * 18, 38, 63, *db, false, p);
            }
        }
        RenderTarget::Playlist => {
            if let Some(pledit) = skin.sprite("pledit.bmp") {
                // Title strip and bottom bar from the classic sheet, list fill from pledit.txt.
                c.blit(
                    pledit,
                    0,
                    0,
                    275.min(pledit.width),
                    20.min(pledit.height),
                    0,
                    0,
                );
                if pledit.height >= 38 {
                    c.blit(
                        pledit,
                        0,
                        pledit.height.saturating_sub(38),
                        275.min(pledit.width),
                        38.min(pledit.height),
                        0,
                        78,
                    );
                }
            }
            c.fill_rect(12, 20, 251, 58, skin.playlist.normal_bg);
            for (i, row) in demo.playlist.iter().enumerate() {
                let y = 22 + i as i32 * 11;
                if i == demo.selected {
                    c.fill_rect(12, y, 251, 11, skin.playlist.selected_bg);
                    c.text(16, y + 2, row, skin.playlist.current);
                } else {
                    c.text(16, y + 2, row, skin.playlist.normal);
                }
            }
        }
    }
    c
}

fn draw_classic_time(c: &mut Canvas, nums: &crate::model::SpriteSheet, x: i32, y: i32, text: &str) {
    let mut cx = x;
    for ch in text.chars() {
        if ch == ':' {
            cx += 4;
            continue;
        }
        if let Some(d) = ch.to_digit(10) {
            let src_x = d * 9;
            if src_x + 9 <= nums.width {
                c.blit(nums, src_x, 0, 9, 13.min(nums.height), cx, y);
            }
            cx += 9;
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_spectrum(
    c: &mut Canvas,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    demo: &DemoState,
    low: Rgb,
    high: Rgb,
) {
    let bars = demo.spectrum.len().max(1) as i32;
    let gap = 1;
    let bw = ((w - gap * (bars - 1)) / bars).max(1);
    for (i, value) in demo.spectrum.iter().enumerate() {
        let bh = ((*value).clamp(0.0, 1.0) * h as f32).round() as i32;
        let bh = bh.clamp(0, h);
        let bx = x + i as i32 * (bw + gap);
        if bx + bw > x + w {
            break;
        }
        let color = if *value > 0.72 { high } else { low };
        c.fill_rect(bx, y + h - bh, bw.min(x + w - bx), bh, color);
    }
}

fn draw_slider(
    c: &mut Canvas,
    x: i32,
    y: i32,
    h: i32,
    db: f32,
    preamp: bool,
    p: &crate::model::Palette,
) {
    c.fill_rect(x + 6, y, 2, h, p.panel);
    c.vline(x + 6, y, h, p.line);
    for tick in 0..=4 {
        let ty = y + tick * (h / 4);
        c.hline(x + 3, ty, 8, p.line);
    }
    let t = ((db + 12.0) / 24.0).clamp(0.0, 1.0);
    let knob_y = y + ((1.0 - t) * (h - 8) as f32).round() as i32;
    c.fill_round_rect(x, knob_y, 14, 8, p.canvas);
    c.stroke_round_rect(x, knob_y, 14, 8, p.key_line);
    c.hline(x + 2, knob_y + 4, 10, if preamp { p.accent } else { p.ink });
}

fn draw_eq_curve(c: &mut Canvas, values: &[f32; 11], p: &crate::model::Palette) {
    let mut prev: Option<(i32, i32)> = None;
    for (i, db) in values.iter().enumerate().skip(1) {
        let x = 28 + i as i32 * 21 + 7;
        let t = ((db + 12.0) / 24.0).clamp(0.0, 1.0);
        let y = 22 + ((1.0 - t) * 56.0).round() as i32;
        if let Some((px, py)) = prev {
            draw_soft_line(c, px, py, x, y, p.accent);
        }
        prev = Some((x, y));
    }
}

fn draw_soft_line(c: &mut Canvas, x0: i32, y0: i32, x1: i32, y1: i32, color: Rgb) {
    let dx = (x1 - x0).abs();
    let dy = (y1 - y0).abs();
    let sx = if x0 < x1 { 1 } else { -1 };
    let sy = if y0 < y1 { 1 } else { -1 };
    let mut err = dx - dy;
    let mut x = x0;
    let mut y = y0;
    loop {
        c.blend(x, y, color, 90);
        if x == x1 && y == y1 {
            break;
        }
        let e2 = 2 * err;
        if e2 > -dy {
            err -= dy;
            x += sx;
        }
        if e2 < dx {
            err += dx;
            y += sy;
        }
    }
}

#[derive(Clone, Copy)]
enum TransportIcon {
    Prev,
    Play,
    Pause,
    Stop,
    Next,
}

fn draw_transport_button(
    c: &mut Canvas,
    x: i32,
    y: i32,
    icon: TransportIcon,
    active: bool,
    p: &crate::model::Palette,
) {
    c.fill_round_rect(x, y, 24, 16, if active { p.accent } else { p.key });
    c.stroke_round_rect(x, y, 24, 16, if active { p.accent } else { p.key_line });
    let ink = if active { p.canvas } else { p.ink };
    match icon {
        TransportIcon::Prev => {
            c.vline(x + 7, y + 4, 8, ink);
            draw_triangle(c, x + 16, y + 8, -1, ink);
        }
        TransportIcon::Play => draw_triangle(c, x + 9, y + 8, 1, ink),
        TransportIcon::Pause => {
            c.fill_rect(x + 8, y + 4, 3, 8, ink);
            c.fill_rect(x + 13, y + 4, 3, 8, ink);
        }
        TransportIcon::Stop => c.fill_rect(x + 8, y + 4, 8, 8, ink),
        TransportIcon::Next => {
            draw_triangle(c, x + 8, y + 8, 1, ink);
            c.vline(x + 16, y + 4, 8, ink);
        }
    }
}

fn draw_triangle(c: &mut Canvas, x: i32, cy: i32, dir: i32, color: Rgb) {
    for i in 0..7 {
        let h = 7 - i;
        let px = if dir > 0 { x + i } else { x - i };
        c.vline(px, cy - h / 2, h.max(1), color);
    }
}

fn draw_toggle(c: &mut Canvas, x: i32, y: i32, label: &str, on: bool, p: &crate::model::Palette) {
    draw_key(c, x, y, 18, 10, label, on, false, p);
}

#[allow(clippy::too_many_arguments)]
fn draw_key(
    c: &mut Canvas,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    label: &str,
    on: bool,
    pressed: bool,
    p: &crate::model::Palette,
) {
    let fill = if pressed {
        p.pressed
    } else if on {
        p.ink
    } else {
        p.key
    };
    c.fill_round_rect(x, y, w, h, fill);
    c.stroke_round_rect(x, y, w, h, if on { p.ink } else { p.key_line });
    let tw = text_width(label) as i32;
    c.text(
        x + (w - tw) / 2,
        y + ((h - 7) / 2).max(1),
        label,
        if on { p.canvas } else { p.ink },
    );
}

fn clip_text(text: &str, max_chars: usize) -> String {
    let count = text.chars().count();
    if count <= max_chars {
        text.to_string()
    } else {
        text.chars()
            .take(max_chars.saturating_sub(1))
            .collect::<String>()
            + "."
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::classic::write_synthetic_wsz;
    use crate::load_skin;
    use crate::original::skin_from_toml;

    fn studio_skin() -> Skin {
        skin_from_toml(include_str!("../../../skins/ulm-studio/skin.toml")).unwrap()
    }

    #[test]
    fn original_main_is_classic_size() {
        let skin = studio_skin();
        let demo = DemoState::default();
        let c1 = render_player(&skin, RenderTarget::Main, Scale::X1, &demo);
        let c2 = render_player(&skin, RenderTarget::Main, Scale::X2, &demo);
        assert_eq!((c1.width, c1.height), (275, 116));
        assert_eq!((c2.width, c2.height), (550, 232));
    }

    #[test]
    fn charcoal_skin_keeps_vermilion_play() {
        let skin =
            skin_from_toml(include_str!("../../../skins/ulm-studio-dark/skin.toml")).unwrap();
        assert_eq!(skin.meta.name, "Ulm Studio (Charcoal)");
        assert_eq!(
            skin.palette.canvas,
            crate::model::Rgb::new(0x1A, 0x1A, 0x19)
        );
        assert_eq!(
            skin.palette.accent,
            crate::model::Rgb::new(0xD9, 0x4E, 0x1F)
        );
        let canvas = render_player(&skin, RenderTarget::Main, Scale::X1, &DemoState::default());
        assert_eq!((canvas.width, canvas.height), (275, 116));
    }

    #[test]
    fn classic_render_uses_main_sheet() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("synth.wsz");
        write_synthetic_wsz(&path).unwrap();
        let skin = load_skin(&path).unwrap();
        let canvas = render_player(&skin, RenderTarget::Main, Scale::X1, &DemoState::default());
        // Body pixel below the title strip comes from the synthetic main.bmp fill.
        let i = ((20 * 275 + 2) * 4) as usize;
        assert_eq!(canvas.rgba[i], 0x40);
        assert_eq!(canvas.rgba[i + 1], 0x44);
        assert_eq!(canvas.rgba[i + 2], 0x48);
    }
}
