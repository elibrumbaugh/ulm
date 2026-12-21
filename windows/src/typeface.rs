//! Liberation Sans / Mono, subset for the chrome.
//!
//! Digits and clocks use the mono face so time and playlist durations stay
//! tabular. Labels use Sans. The files are SIL OFL subsets; see
//! `assets/fonts/OFL-Liberation.txt`.

use std::collections::HashMap;
use std::sync::OnceLock;

use fontdue::Font;

use crate::canvas::{Canvas, Color};

/// Which cut to draw.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Face {
    /// UI labels.
    Sans,
    /// Time readout.
    SansBold,
    /// Tabular digits.
    Mono,
}

struct Glyph {
    bitmap: Vec<u8>,
    width: u32,
    height: u32,
    xmin: i32,
    ymin: i32,
    advance: f32,
}

fn font(face: Face) -> &'static Font {
    static SANS: OnceLock<Font> = OnceLock::new();
    static BOLD: OnceLock<Font> = OnceLock::new();
    static MONO: OnceLock<Font> = OnceLock::new();
    let slot = match face {
        Face::Sans => &SANS,
        Face::SansBold => &BOLD,
        Face::Mono => &MONO,
    };
    slot.get_or_init(|| {
        let bytes: &[u8] = match face {
            Face::Sans => include_bytes!("../assets/fonts/LiberationSans-Regular.ttf"),
            Face::SansBold => include_bytes!("../assets/fonts/LiberationSans-Bold.ttf"),
            Face::Mono => include_bytes!("../assets/fonts/LiberationMono-Regular.ttf"),
        };
        Font::from_bytes(
            bytes,
            fontdue::FontSettings {
                scale: 1.0,
                ..fontdue::FontSettings::default()
            },
        )
        .expect("embedded Liberation subset")
    })
}

fn glyph(face: Face, ch: char, size: f32) -> Glyph {
    let key = (face, ch, size.to_bits());
    thread_local! {
        static CACHE: std::cell::RefCell<HashMap<(Face, char, u32), Glyph>> =
            std::cell::RefCell::new(HashMap::new());
    }
    CACHE.with(|cache| {
        let mut cache = cache.borrow_mut();
        if let Some(found) = cache.get(&key) {
            return Glyph {
                bitmap: found.bitmap.clone(),
                width: found.width,
                height: found.height,
                xmin: found.xmin,
                ymin: found.ymin,
                advance: found.advance,
            };
        }
        let (metrics, bitmap) = font(face).rasterize(ch, size);
        let glyph = Glyph {
            bitmap,
            width: metrics.width as u32,
            height: metrics.height as u32,
            xmin: metrics.xmin,
            ymin: metrics.ymin,
            advance: metrics.advance_width,
        };
        cache.insert(
            key,
            Glyph {
                bitmap: glyph.bitmap.clone(),
                width: glyph.width,
                height: glyph.height,
                xmin: glyph.xmin,
                ymin: glyph.ymin,
                advance: glyph.advance,
            },
        );
        glyph
    })
}

fn ascent(face: Face, size: f32) -> f32 {
    font(face)
        .horizontal_line_metrics(size)
        .map(|metrics| metrics.ascent)
        .unwrap_or(size * 0.8)
}

/// Width of `text` in pixels, including tracking between glyphs.
pub fn measure(face: Face, text: &str, size: f32, tracking: f32) -> f32 {
    let mut width = 0.0;
    let mut count = 0usize;
    for ch in text.chars() {
        width += glyph(face, ch, size).advance;
        count += 1;
    }
    if count > 1 {
        width += tracking * (count - 1) as f32;
    }
    width
}

/// Draw `text` with its em-box top at `y`.
pub fn draw(
    canvas: &mut Canvas,
    face: Face,
    text: &str,
    x: f32,
    y: f32,
    size: f32,
    tracking: f32,
    color: Color,
) {
    if size < 1.0 || text.is_empty() {
        return;
    }
    let baseline = y + ascent(face, size);
    let mut pen = x;
    for ch in text.chars() {
        let glyph = glyph(face, ch, size);
        let left = (pen + glyph.xmin as f32).floor() as i32;
        let top = (baseline - (glyph.ymin + glyph.height as i32) as f32).floor() as i32;
        for row in 0..glyph.height {
            for col in 0..glyph.width {
                let coverage = glyph.bitmap[(row * glyph.width + col) as usize] as f32 / 255.0;
                if coverage > 0.0 {
                    canvas.blend(left + col as i32, top + row as i32, color, coverage);
                }
            }
        }
        pen += glyph.advance + tracking;
    }
}

/// Truncate with an ellipsis so the text fits `max_width`.
pub fn ellipsize(face: Face, text: &str, size: f32, tracking: f32, max_width: f32) -> String {
    if measure(face, text, size, tracking) <= max_width {
        return text.to_string();
    }
    let mut clipped: String = text.chars().collect();
    while !clipped.is_empty() {
        clipped.pop();
        let candidate = format!("{clipped}…");
        if measure(face, &candidate, size, tracking) <= max_width {
            return candidate;
        }
    }
    "…".into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mono_digits_are_tabular() {
        let size = 16.0;
        let zero = measure(Face::Mono, "0", size, 0.0);
        let one = measure(Face::Mono, "1", size, 0.0);
        assert!((zero - one).abs() < 0.01);
        let clock = measure(Face::Mono, "00:01", size, 0.0);
        assert!(clock > zero * 4.0);
    }
}
