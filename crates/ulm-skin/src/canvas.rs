//! Integer-pixel software canvas. All drawing is nearest-neighbour.

use crate::font::{glyph, GLYPH_H, GLYPH_W};
use crate::model::{Rgb, SpriteSheet};

/// RGBA framebuffer.
#[derive(Clone, Debug)]
pub struct Canvas {
    /// Width.
    pub width: u32,
    /// Height.
    pub height: u32,
    /// Row-major RGBA.
    pub rgba: Vec<u8>,
}

impl Canvas {
    /// New canvas filled with `color`.
    pub fn new(width: u32, height: u32, color: Rgb) -> Self {
        let mut c = Self {
            width,
            height,
            rgba: vec![0; (width * height * 4) as usize],
        };
        c.fill(color);
        c
    }

    /// Fill the whole canvas.
    pub fn fill(&mut self, color: Rgb) {
        for px in self.rgba.chunks_exact_mut(4) {
            px[0] = color.r;
            px[1] = color.g;
            px[2] = color.b;
            px[3] = 255;
        }
    }

    /// Plot one pixel if in bounds.
    pub fn put(&mut self, x: i32, y: i32, color: Rgb) {
        if x < 0 || y < 0 {
            return;
        }
        let (x, y) = (x as u32, y as u32);
        if x >= self.width || y >= self.height {
            return;
        }
        let i = ((y * self.width + x) * 4) as usize;
        self.rgba[i] = color.r;
        self.rgba[i + 1] = color.g;
        self.rgba[i + 2] = color.b;
        self.rgba[i + 3] = 255;
    }

    /// Filled rectangle.
    pub fn fill_rect(&mut self, x: i32, y: i32, w: i32, h: i32, color: Rgb) {
        for yy in y..y + h {
            for xx in x..x + w {
                self.put(xx, yy, color);
            }
        }
    }

    /// 1px rectangle outline.
    pub fn stroke_rect(&mut self, x: i32, y: i32, w: i32, h: i32, color: Rgb) {
        if w <= 0 || h <= 0 {
            return;
        }
        for xx in x..x + w {
            self.put(xx, y, color);
            self.put(xx, y + h - 1, color);
        }
        for yy in y..y + h {
            self.put(x, yy, color);
            self.put(x + w - 1, yy, color);
        }
    }

    /// Blend `color` over the existing pixel.
    pub fn blend(&mut self, x: i32, y: i32, color: Rgb, alpha: u8) {
        if x < 0 || y < 0 {
            return;
        }
        let (x, y) = (x as u32, y as u32);
        if x >= self.width || y >= self.height {
            return;
        }
        let i = ((y * self.width + x) * 4) as usize;
        let a = alpha as u16;
        let ia = 255 - a;
        self.rgba[i] = ((color.r as u16 * a + self.rgba[i] as u16 * ia) / 255) as u8;
        self.rgba[i + 1] = ((color.g as u16 * a + self.rgba[i + 1] as u16 * ia) / 255) as u8;
        self.rgba[i + 2] = ((color.b as u16 * a + self.rgba[i + 2] as u16 * ia) / 255) as u8;
        self.rgba[i + 3] = 255;
    }

    /// Filled rounded rectangle with a 2 px corner cut.
    pub fn fill_round_rect(&mut self, x: i32, y: i32, w: i32, h: i32, color: Rgb) {
        if w <= 0 || h <= 0 {
            return;
        }
        self.fill_rect(x + 1, y, w - 2, h, color);
        self.fill_rect(x, y + 1, w, h - 2, color);
    }

    /// Hairline rounded rectangle.
    pub fn stroke_round_rect(&mut self, x: i32, y: i32, w: i32, h: i32, color: Rgb) {
        if w <= 2 || h <= 2 {
            self.stroke_rect(x, y, w, h, color);
            return;
        }
        self.hline(x + 1, y, w - 2, color);
        self.hline(x + 1, y + h - 1, w - 2, color);
        self.vline(x, y + 1, h - 2, color);
        self.vline(x + w - 1, y + 1, h - 2, color);
    }

    /// Horizontal line.
    pub fn hline(&mut self, x: i32, y: i32, w: i32, color: Rgb) {
        for xx in x..x + w {
            self.put(xx, y, color);
        }
    }

    /// Vertical line.
    pub fn vline(&mut self, x: i32, y: i32, h: i32, color: Rgb) {
        for yy in y..y + h {
            self.put(x, yy, color);
        }
    }

    /// Blit a sprite, optionally from a source rect.
    #[allow(clippy::too_many_arguments)]
    pub fn blit(
        &mut self,
        sheet: &SpriteSheet,
        src_x: u32,
        src_y: u32,
        w: u32,
        h: u32,
        dst_x: i32,
        dst_y: i32,
    ) {
        for y in 0..h {
            for x in 0..w {
                if let Some(px) = sheet.pixel(src_x + x, src_y + y) {
                    if px[3] < 16 {
                        continue;
                    }
                    self.put(
                        dst_x + x as i32,
                        dst_y + y as i32,
                        Rgb::new(px[0], px[1], px[2]),
                    );
                }
            }
        }
    }

    /// Draw bitmap text. Returns the x advance.
    pub fn text(&mut self, x: i32, y: i32, text: &str, color: Rgb) -> i32 {
        let mut cx = x;
        for ch in text.chars() {
            let g = glyph(ch);
            for (row, bits) in g.iter().enumerate() {
                for col in 0..GLYPH_W {
                    if bits & (1 << (GLYPH_W - 1 - col)) != 0 {
                        self.put(cx + col as i32, y + row as i32, color);
                    }
                }
            }
            cx += (GLYPH_W + 1) as i32;
        }
        cx - x
    }

    /// Integer nearest-neighbour scale.
    pub fn scale(&self, factor: u32) -> Canvas {
        let factor = factor.max(1);
        if factor == 1 {
            return self.clone();
        }
        let mut out = Canvas::new(self.width * factor, self.height * factor, Rgb::new(0, 0, 0));
        for y in 0..self.height {
            for x in 0..self.width {
                let i = ((y * self.width + x) * 4) as usize;
                let color = Rgb::new(self.rgba[i], self.rgba[i + 1], self.rgba[i + 2]);
                out.fill_rect(
                    (x * factor) as i32,
                    (y * factor) as i32,
                    factor as i32,
                    factor as i32,
                    color,
                );
            }
        }
        out
    }

    /// Encode as PNG bytes.
    pub fn to_png(&self) -> Result<Vec<u8>, image::ImageError> {
        let img = image::RgbaImage::from_raw(self.width, self.height, self.rgba.clone())
            .expect("canvas dimensions match buffer");
        let mut buf = Vec::new();
        let encoder = image::codecs::png::PngEncoder::new(&mut buf);
        image::ImageEncoder::write_image(
            encoder,
            img.as_raw(),
            self.width,
            self.height,
            image::ExtendedColorType::Rgba8,
        )?;
        Ok(buf)
    }
}

const _: u32 = GLYPH_H;
