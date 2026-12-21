//! Headless proofs of the Windows shell.

use std::path::Path;

use crate::canvas::{Canvas, Color, Rect};
use crate::engine::{PlayState, RepeatMode};
use crate::geometry::{CompactMetrics, IntegerScale};
use crate::paint::{render_tower, PlaybackView};
use crate::palette::SkinPalette;
use crate::typeface::{self, Face};

/// Write the Bone + Charcoal tower proof.
pub fn write_preview(path: &Path) -> Result<(), image::ImageError> {
    let image = render_windows_preview();
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).ok();
    }
    image.save_png(path)
}

/// Bone and Charcoal towers with the Windows shell's rendering metrics.
pub fn render_windows_preview() -> Canvas {
    let view = demo_view();
    let bone = render_tower(
        &SkinPalette::bone(),
        &view,
        CompactMetrics::PLAYLIST_DEFAULT_HEIGHT,
        IntegerScale::Two,
    );
    let charcoal = render_tower(
        &SkinPalette::charcoal(),
        &view,
        CompactMetrics::PLAYLIST_DEFAULT_HEIGHT,
        IntegerScale::Two,
    );
    let margin = 96u32;
    let gap = 72u32;
    let caption_h = 88u32;
    let width = margin + bone.width + gap + charcoal.width + margin;
    let height = margin + bone.height + 28 + caption_h + margin / 2;
    let mut out = Canvas::new(width, height);
    out.fill(Color::rgb(0xE8, 0xE4, 0xDC));
    out.blit(margin as i32, margin as i32, &bone);
    out.blit((margin + bone.width + gap) as i32, margin as i32, &charcoal);
    let caption_y = margin + bone.height + 36;
    typeface::draw(
        &mut out,
        Face::Sans,
        "ULM FOR WINDOWS",
        margin as f32,
        caption_y as f32,
        13.0,
        1.4,
        Color::rgb(0x6B, 0x67, 0x60),
    );
    typeface::draw(
        &mut out,
        Face::Mono,
        "WS_POPUP   275×116   PLAYLIST 275×232   2× INTEGER   PER-MONITOR DPI V2   SMTC",
        margin as f32,
        caption_y as f32 + 22.0,
        12.0,
        0.0,
        Color::rgb(0x1A, 0x1A, 0x1A),
    );
    let _ = Rect {
        x: 0.0,
        y: 0.0,
        w: 0.0,
        h: 0.0,
    };
    out
}

/// The same programme the macOS proofs use, so the towers can be compared.
pub fn demo_view() -> PlaybackView {
    PlaybackView {
        state: PlayState::Playing,
        position: 1.0,
        duration: Some(12.0),
        volume: 0.78,
        shuffle: false,
        repeat_mode: RepeatMode::Off,
        title: "study-no-4".into(),
        source_line: "WAV · 22.1 kHz · MONO".into(),
        show_remaining: false,
        oscilloscope: false,
        spectrum: vec![
            0.22, 0.40, 0.68, 0.52, 0.30, 0.18, 0.46, 0.58, 0.26, 0.14, 0.10, 0.20, 0.12, 0.08,
            0.16, 0.24, 0.12, 0.07, 0.05, 0.06, 0.04, 0.04, 0.03, 0.03,
        ],
        peaks: vec![
            0.34, 0.55, 0.86, 0.68, 0.42, 0.28, 0.60, 0.74, 0.38, 0.22, 0.16, 0.30, 0.18, 0.12,
            0.22, 0.32, 0.18, 0.10, 0.08, 0.08, 0.06, 0.05, 0.04, 0.04,
        ],
        scope: Vec::new(),
        eq_on: true,
        gains: [-1.0, 4.5, 3.0, 1.5, 0.0, -1.0, 0.5, 2.5, 4.0, 4.5, 4.5],
        rows: vec![
            row("study-no-4", 12.0),
            row("grid-and-measure", 222.0),
            row("warm-grey", 198.0),
            row("ten-bands", 145.0),
            row("shade-mode", 87.0),
        ],
        current: Some(0),
        selected: Some(0),
        eq_visible: true,
        pl_visible: true,
    }
}

fn row(title: &str, secs: f64) -> crate::engine::PlaylistRow {
    crate::engine::PlaylistRow {
        title: title.into(),
        duration_secs: Some(secs),
    }
}
