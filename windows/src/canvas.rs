//! Software framebuffer used by the shell preview and the Win32 blit.

use crate::palette::Rgb;

/// Straight RGBA colour.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Color {
    /// Red.
    pub r: u8,
    /// Green.
    pub g: u8,
    /// Blue.
    pub b: u8,
    /// Alpha.
    pub a: u8,
}

impl Color {
    /// Opaque RGB.
    pub const fn rgb(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b, a: 255 }
    }

    /// From a skin colour.
    pub const fn from_rgb(rgb: Rgb) -> Self {
        Self {
            r: rgb.r,
            g: rgb.g,
            b: rgb.b,
            a: 255,
        }
    }
}

/// Top-down RGBA image.
#[derive(Clone, Debug)]
pub struct Canvas {
    /// Width in pixels.
    pub width: u32,
    /// Height in pixels.
    pub height: u32,
    pixels: Vec<u8>,
    clip: Option<Rect>,
}

/// Device-pixel rectangle.
#[derive(Clone, Copy, Debug)]
pub struct Rect {
    /// Left.
    pub x: f32,
    /// Top.
    pub y: f32,
    /// Width.
    pub w: f32,
    /// Height.
    pub h: f32,
}

impl Canvas {
    /// Transparent buffer.
    pub fn new(width: u32, height: u32) -> Self {
        Self {
            width,
            height,
            pixels: vec![0; (width as usize) * (height as usize) * 4],
            clip: None,
        }
    }

    /// Fill every pixel.
    pub fn fill(&mut self, color: Color) {
        for px in self.pixels.chunks_exact_mut(4) {
            px[0] = color.r;
            px[1] = color.g;
            px[2] = color.b;
            px[3] = color.a;
        }
    }

    /// Restrict later drawing. Pass `None` to clear.
    pub fn set_clip(&mut self, clip: Option<Rect>) {
        self.clip = clip;
    }

    /// Borrow the pixels.
    pub fn pixels(&self) -> &[u8] {
        &self.pixels
    }

    /// Sample a pixel. Out of range is transparent black.
    pub fn get(&self, x: i32, y: i32) -> Color {
        if x < 0 || y < 0 || x >= self.width as i32 || y >= self.height as i32 {
            return Color::rgb(0, 0, 0);
        }
        let i = ((y as u32 * self.width + x as u32) * 4) as usize;
        Color {
            r: self.pixels[i],
            g: self.pixels[i + 1],
            b: self.pixels[i + 2],
            a: self.pixels[i + 3],
        }
    }

    /// Coverage-aware source-over blend.
    pub fn blend(&mut self, x: i32, y: i32, color: Color, coverage: f32) {
        if coverage <= 0.0 || color.a == 0 {
            return;
        }
        if let Some(clip) = self.clip {
            if (x as f32) < clip.x
                || (y as f32) < clip.y
                || (x as f32) >= clip.x + clip.w
                || (y as f32) >= clip.y + clip.h
            {
                return;
            }
        }
        if x < 0 || y < 0 || x >= self.width as i32 || y >= self.height as i32 {
            return;
        }
        let i = ((y as u32 * self.width + x as u32) * 4) as usize;
        let a = (color.a as f32 / 255.0) * coverage.clamp(0.0, 1.0);
        if a >= 0.999 {
            self.pixels[i] = color.r;
            self.pixels[i + 1] = color.g;
            self.pixels[i + 2] = color.b;
            self.pixels[i + 3] = 255;
            return;
        }
        let inv = 1.0 - a;
        let dst_a = self.pixels[i + 3] as f32 / 255.0;
        let out_a = a + dst_a * inv;
        if out_a <= 0.0 {
            return;
        }
        for channel in 0..3 {
            let src = match channel {
                0 => color.r,
                1 => color.g,
                _ => color.b,
            } as f32;
            let dst = self.pixels[i + channel] as f32;
            self.pixels[i + channel] = ((src * a + dst * dst_a * inv) / out_a).round() as u8;
        }
        self.pixels[i + 3] = (out_a * 255.0).round() as u8;
    }

    /// Antialiased axis-aligned fill.
    pub fn fill_rect(&mut self, rect: Rect, color: Color) {
        if rect.w <= 0.0 || rect.h <= 0.0 {
            return;
        }
        let x0 = rect.x.floor() as i32;
        let y0 = rect.y.floor() as i32;
        let x1 = (rect.x + rect.w).ceil() as i32;
        let y1 = (rect.y + rect.h).ceil() as i32;
        for y in y0..y1 {
            let cy = interval_coverage(y as f32, rect.y, rect.y + rect.h);
            if cy <= 0.0 {
                continue;
            }
            for x in x0..x1 {
                let cx = interval_coverage(x as f32, rect.x, rect.x + rect.w);
                let cov = cx * cy;
                if cov > 0.0 {
                    self.blend(x, y, color, cov);
                }
            }
        }
    }

    /// Antialiased rounded rectangle.
    pub fn fill_round(&mut self, rect: Rect, radius: f32, color: Color) {
        self.cover_round(rect, radius, 0.0, color, true);
    }

    /// Centered stroke of a rounded rectangle.
    pub fn stroke_round(&mut self, rect: Rect, radius: f32, stroke: f32, color: Color) {
        self.cover_round(rect, radius, stroke, color, false);
    }

    fn cover_round(&mut self, rect: Rect, radius: f32, stroke: f32, color: Color, fill: bool) {
        if rect.w <= 0.5 || rect.h <= 0.5 {
            return;
        }
        let radius = radius.max(0.0).min(rect.w * 0.5).min(rect.h * 0.5);
        let pad = if fill { 1.0 } else { stroke + 1.0 };
        let x0 = (rect.x - pad).floor() as i32;
        let y0 = (rect.y - pad).floor() as i32;
        let x1 = (rect.x + rect.w + pad).ceil() as i32;
        let y1 = (rect.y + rect.h + pad).ceil() as i32;
        for y in y0..y1 {
            for x in x0..x1 {
                let sd = sd_round_rect(x as f32 + 0.5, y as f32 + 0.5, rect, radius);
                let cov = if fill {
                    (0.5 - sd).clamp(0.0, 1.0)
                } else {
                    (stroke * 0.5 + 0.5 - sd.abs()).clamp(0.0, 1.0)
                };
                if cov > 0.0 {
                    self.blend(x, y, color, cov);
                }
            }
        }
    }

    /// Filled triangle.
    pub fn fill_tri(&mut self, ax: f32, ay: f32, bx: f32, by: f32, cx: f32, cy: f32, color: Color) {
        let min_x = ax.min(bx).min(cx).floor() as i32;
        let max_x = ax.max(bx).max(cx).ceil() as i32;
        let min_y = ay.min(by).min(cy).floor() as i32;
        let max_y = ay.max(by).max(cy).ceil() as i32;
        let area = edge(ax, ay, bx, by, cx, cy);
        if area.abs() < 0.001 {
            return;
        }
        for y in min_y..max_y {
            for x in min_x..max_x {
                let px = x as f32 + 0.5;
                let py = y as f32 + 0.5;
                let w0 = edge(bx, by, cx, cy, px, py) / area;
                let w1 = edge(cx, cy, ax, ay, px, py) / area;
                let w2 = edge(ax, ay, bx, by, px, py) / area;
                if w0 >= 0.0 && w1 >= 0.0 && w2 >= 0.0 {
                    self.blend(x, y, color, 1.0);
                }
            }
        }
    }

    /// Copy an opaque image. Used to stack windows.
    pub fn blit(&mut self, dx: i32, dy: i32, src: &Canvas) {
        for y in 0..src.height as i32 {
            for x in 0..src.width as i32 {
                let color = src.get(x, y);
                if color.a > 0 {
                    self.blend(dx + x, dy + y, color, 1.0);
                }
            }
        }
    }

    /// Nearest-neighbour scale of `src` into `rect`. Used for classic sprites.
    pub fn blit_nearest(&mut self, rect: Rect, src_w: u32, src_h: u32, rgba: &[u8]) {
        if src_w == 0 || src_h == 0 || rect.w < 1.0 || rect.h < 1.0 {
            return;
        }
        let x0 = rect.x.floor() as i32;
        let y0 = rect.y.floor() as i32;
        let x1 = (rect.x + rect.w).ceil() as i32;
        let y1 = (rect.y + rect.h).ceil() as i32;
        for y in y0..y1 {
            let v = ((y as f32 - rect.y) / rect.h * src_h as f32) as u32;
            if v >= src_h {
                continue;
            }
            for x in x0..x1 {
                let u = ((x as f32 - rect.x) / rect.w * src_w as f32) as u32;
                if u >= src_w {
                    continue;
                }
                let i = ((v * src_w + u) * 4) as usize;
                if i + 3 >= rgba.len() {
                    continue;
                }
                self.blend(
                    x,
                    y,
                    Color {
                        r: rgba[i],
                        g: rgba[i + 1],
                        b: rgba[i + 2],
                        a: rgba[i + 3],
                    },
                    1.0,
                );
            }
        }
    }

    /// Write a PNG.
    pub fn save_png(&self, path: &std::path::Path) -> Result<(), image::ImageError> {
        image::save_buffer(
            path,
            &self.pixels,
            self.width,
            self.height,
            image::ExtendedColorType::Rgba8,
        )
    }
}

fn interval_coverage(pixel: f32, start: f32, end: f32) -> f32 {
    let lo = start.max(pixel);
    let hi = end.min(pixel + 1.0);
    (hi - lo).max(0.0)
}

fn sd_round_rect(px: f32, py: f32, rect: Rect, radius: f32) -> f32 {
    let cx = rect.x + rect.w * 0.5;
    let cy = rect.y + rect.h * 0.5;
    let qx = (px - cx).abs() - (rect.w * 0.5 - radius);
    let qy = (py - cy).abs() - (rect.h * 0.5 - radius);
    let outside = qx.max(0.0).hypot(qy.max(0.0));
    outside + qx.max(qy).min(0.0) - radius
}

fn edge(ax: f32, ay: f32, bx: f32, by: f32, cx: f32, cy: f32) -> f32 {
    (cx - ax) * (by - ay) - (cy - ay) * (bx - ax)
}
