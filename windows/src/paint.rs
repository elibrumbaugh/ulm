//! Ulm Studio chrome, painted in the same logical grid as the macOS shell.

use crate::canvas::{Canvas, Color, Rect};
use crate::engine::{PlayState, PlaylistRow, RepeatMode};
use crate::geometry::{CompactMetrics, DockedEdges, IntegerScale};
use crate::input::format_clock;
use crate::palette::{BonePlaylist, SkinPalette};
use crate::theme::Appearance;
use crate::typeface::{self, Face};

/// Everything the compact windows need to draw one frame.
#[derive(Clone, Debug)]
pub struct PlaybackView {
    /// Transport.
    pub state: PlayState,
    /// Position in seconds.
    pub position: f64,
    /// Duration, when known.
    pub duration: Option<f64>,
    /// Linear volume.
    pub volume: f32,
    /// Shuffle.
    pub shuffle: bool,
    /// Repeat.
    pub repeat_mode: RepeatMode,
    /// Aperture title.
    pub title: String,
    /// Codec line, or `SPOTIFY · Artist` in companion mode.
    pub source_line: String,
    /// Show remaining time.
    pub show_remaining: bool,
    /// Oscilloscope instead of spectrum.
    pub oscilloscope: bool,
    /// Spectrum bars.
    pub spectrum: Vec<f32>,
    /// Peak-hold caps.
    pub peaks: Vec<f32>,
    /// Oscilloscope samples.
    pub scope: Vec<f32>,
    /// EQ power.
    pub eq_on: bool,
    /// Preamp then ten bands, in dB.
    pub gains: [f32; 11],
    /// Playlist rows.
    pub rows: Vec<PlaylistRow>,
    /// Playing row.
    pub current: Option<usize>,
    /// Selected row.
    pub selected: Option<usize>,
    /// EQ window is open.
    pub eq_visible: bool,
    /// Playlist window is open.
    pub pl_visible: bool,
}

/// Which control is pressed or hovered, if any.
#[derive(Clone, Copy, Debug, Default)]
pub struct Pointer {
    /// Pressed control id.
    pub pressed: Option<&'static str>,
    /// Hovered control id.
    pub hovered: Option<&'static str>,
}

/// Paint the main window.
pub fn render_main(
    palette: &SkinPalette,
    view: &PlaybackView,
    shaded: bool,
    docked: DockedEdges,
    scale: IntegerScale,
    pointer: Pointer,
) -> Canvas {
    let height = if shaded {
        CompactMetrics::SHADE_HEIGHT as f32
    } else {
        CompactMetrics::HEIGHT as f32
    };
    let mut paint = Paint::new(
        palette,
        scale,
        pointer,
        CompactMetrics::WIDTH as f32,
        height,
    );
    paint.chassis(docked);
    if palette.classic {
        paint.classic_main(view, shaded);
    } else {
        paint.studio_main(view, shaded);
    }
    paint.canvas
}

/// Paint the equalizer.
pub fn render_equalizer(
    palette: &SkinPalette,
    view: &PlaybackView,
    shaded: bool,
    docked: DockedEdges,
    scale: IntegerScale,
    pointer: Pointer,
) -> Canvas {
    let height = if shaded {
        CompactMetrics::SHADE_HEIGHT as f32
    } else {
        CompactMetrics::HEIGHT as f32
    };
    let mut paint = Paint::new(
        palette,
        scale,
        pointer,
        CompactMetrics::WIDTH as f32,
        height,
    );
    paint.chassis(docked);
    if palette.classic {
        paint.word(
            "EQUALIZER",
            6.0,
            3.0,
            8.0,
            paint.col(palette.ink),
            Face::Mono,
            0.0,
        );
    } else {
        paint.studio_title("EQUALIZER", shaded, false);
    }
    paint.key("eqon", 148.0, 2.5, 22.0, 9.0, "ON", view.eq_on, false);
    paint.key("preset", 174.0, 2.5, 42.0, 9.0, "PRESET", false, false);
    if !shaded {
        paint.equalizer_body(view);
    }
    paint.canvas
}

/// Paint the playlist editor.
pub fn render_playlist(
    palette: &SkinPalette,
    view: &PlaybackView,
    width: f64,
    height: f64,
    shaded: bool,
    docked: DockedEdges,
    scale: IntegerScale,
    pointer: Pointer,
) -> Canvas {
    let width = width as f32;
    let height = if shaded {
        CompactMetrics::SHADE_HEIGHT as f32
    } else {
        height as f32
    };
    let mut paint = Paint::new(palette, scale, pointer, width, height);
    paint.chassis(docked);
    if palette.classic {
        paint.word(
            "PLAYLIST",
            6.0,
            3.0,
            8.0,
            paint.col(palette.ink),
            Face::Mono,
            0.0,
        );
    } else {
        paint.studio_title("PLAYLIST", shaded, false);
        let count = format!("{} ITEMS", view.rows.len());
        paint.word(
            &count,
            148.0,
            3.5,
            7.0,
            paint.col(palette.muted),
            Face::Mono,
            0.0,
        );
    }
    if !shaded {
        paint.playlist_body(view, height);
    }
    paint.canvas
}

struct Paint<'a> {
    canvas: Canvas,
    palette: &'a SkinPalette,
    scale: f32,
    pointer: Pointer,
    width: f32,
    height: f32,
    studio: bool,
}

impl<'a> Paint<'a> {
    fn new(
        palette: &'a SkinPalette,
        scale: IntegerScale,
        pointer: Pointer,
        width: f32,
        height: f32,
    ) -> Self {
        let factor = scale.factor() as f32;
        let canvas = Canvas::new(
            (width * factor).round() as u32,
            (height * factor).round() as u32,
        );
        Self {
            canvas,
            palette,
            scale: factor,
            pointer,
            width,
            height,
            studio: !palette.classic,
        }
    }

    fn s(&self, value: f32) -> f32 {
        value * self.scale
    }

    fn hair(&self) -> f32 {
        (0.5 * self.scale).max(0.5)
    }

    fn col(&self, rgb: crate::palette::Rgb) -> Color {
        Color::from_rgb(rgb)
    }

    fn rect(&self, x: f32, y: f32, w: f32, h: f32) -> Rect {
        Rect {
            x: self.s(x),
            y: self.s(y),
            w: self.s(w),
            h: self.s(h),
        }
    }

    fn fill(&mut self, x: f32, y: f32, w: f32, h: f32, color: Color) {
        let rect = self.rect(x, y, w, h);
        self.canvas.fill_rect(rect, color);
    }

    fn chassis(&mut self, docked: DockedEdges) {
        let canvas = self.col(self.palette.canvas);
        self.canvas.fill(canvas);
        let frame = if self.studio {
            self.col(self.palette.frame)
        } else {
            self.col(self.palette.ink)
        };
        let stroke = self.hair();
        let width = self.s(self.width);
        let height = self.s(self.height);
        let inset = stroke * 0.5;
        if !docked.top {
            self.canvas.fill_rect(
                Rect {
                    x: inset,
                    y: inset,
                    w: width - stroke,
                    h: stroke,
                },
                frame,
            );
        }
        self.canvas.fill_rect(
            Rect {
                x: inset,
                y: height - inset - stroke * 0.5,
                w: width - stroke,
                h: stroke,
            },
            frame,
        );
        if !docked.left {
            self.canvas.fill_rect(
                Rect {
                    x: inset,
                    y: inset,
                    w: stroke,
                    h: height - stroke,
                },
                frame,
            );
        }
        self.canvas.fill_rect(
            Rect {
                x: width - inset - stroke * 0.5,
                y: inset,
                w: stroke,
                h: height - stroke,
            },
            frame,
        );
        if self.height > 14.0 {
            let rule = if self.studio { 0.5 } else { 1.0 };
            self.fill(
                1.0,
                14.0,
                self.width - 2.0,
                rule,
                self.col(self.palette.line),
            );
        }
    }

    fn word(
        &mut self,
        text: &str,
        x: f32,
        y: f32,
        size: f32,
        color: Color,
        face: Face,
        tracking: f32,
    ) {
        let x = self.s(x);
        let y = self.s(y);
        let size = self.s(size);
        let tracking = self.s(tracking);
        typeface::draw(&mut self.canvas, face, text, x, y, size, tracking, color);
    }

    fn word_right(&mut self, text: &str, right: f32, y: f32, size: f32, color: Color, face: Face) {
        let width = typeface::measure(face, text, self.s(size), 0.0) / self.scale;
        self.word(text, right - width, y, size, color, face, 0.0);
    }

    fn word_center(
        &mut self,
        text: &str,
        x: f32,
        y: f32,
        w: f32,
        h: f32,
        size: f32,
        color: Color,
        face: Face,
    ) {
        let width = typeface::measure(face, text, self.s(size), 0.0) / self.scale;
        let metrics_h = size * 0.92;
        self.word(
            text,
            x + (w - width) * 0.5,
            y + (h - metrics_h) * 0.5,
            size,
            color,
            face,
            0.0,
        );
    }

    fn studio_title(&mut self, word: &str, shaded: bool, grille: bool) {
        self.word(
            word,
            8.0,
            3.0,
            8.0,
            self.col(self.palette.tertiary),
            Face::Sans,
            1.6,
        );
        if !shaded && grille {
            let color = self.col(self.palette.line);
            for row in 0..2 {
                for col in 0..14 {
                    let x = 168.0 + col as f32 * 3.0;
                    let y = 4.5 + row as f32 * 3.0;
                    self.fill(x, y, 1.0, 1.0, color);
                }
            }
        }
        let shade = if shaded { "□" } else { "—" };
        self.micro("shade", self.width - 34.0, shade);
        self.micro("close", self.width - 20.0, "×");
    }

    fn micro(&mut self, id: &'static str, x: f32, label: &str) {
        let rect = self.rect(x, 2.5, 12.0, 9.0);
        self.canvas.stroke_round(
            rect,
            self.s(1.5),
            self.hair(),
            self.col(self.palette.key_line),
        );
        self.word_center(
            label,
            x,
            2.5,
            12.0,
            9.0,
            7.0,
            self.col(self.palette.ink),
            Face::Sans,
        );
        let _ = id;
    }

    fn key(
        &mut self,
        id: &'static str,
        x: f32,
        y: f32,
        w: f32,
        h: f32,
        label: &str,
        active: bool,
        play: bool,
    ) {
        let pressed = self.pointer.pressed == Some(id);
        let hovered = self.pointer.hovered == Some(id) && !pressed;
        let inset = if pressed {
            self.hair() / self.scale
        } else {
            0.0
        };
        let rect = self.rect(x + inset, y + inset, w - inset * 2.0, h - inset * 2.0);
        let (bg, fg) = if play {
            (
                if pressed {
                    self.col(self.palette.pressed)
                } else {
                    self.col(self.palette.accent)
                },
                if pressed {
                    self.col(self.palette.ink)
                } else {
                    self.col(self.palette.canvas)
                },
            )
        } else if pressed || hovered {
            (self.col(self.palette.pressed), self.col(self.palette.ink))
        } else if active {
            (self.col(self.palette.ink), self.col(self.palette.canvas))
        } else if self.studio {
            (self.col(self.palette.key), self.col(self.palette.ink))
        } else {
            (self.col(self.palette.panel), self.col(self.palette.ink))
        };
        let radius = if self.studio { self.s(2.5) } else { 0.0 };
        self.canvas.fill_round(rect, radius, bg);
        let stroke = if play {
            self.col(self.palette.accent)
        } else if active {
            self.col(self.palette.ink)
        } else if self.studio {
            self.col(self.palette.key_line)
        } else {
            self.col(self.palette.ink)
        };
        self.canvas.stroke_round(rect, radius, self.hair(), stroke);
        let size = if self.studio { 6.5 } else { 7.0 };
        self.word_center(
            label,
            x + inset,
            y + inset,
            w - inset * 2.0,
            h - inset * 2.0,
            size,
            fg,
            Face::Sans,
        );
    }

    fn aperture(&mut self, x: f32, y: f32, w: f32, h: f32) {
        let rect = self.rect(x, y, w, h);
        if self.studio {
            self.canvas
                .fill_round(rect, self.s(3.0), self.col(self.palette.vis_bg));
            self.canvas
                .stroke_round(rect, self.s(3.0), self.hair(), self.col(self.palette.frame));
        } else {
            self.canvas.fill_rect(rect, self.col(self.palette.vis_bg));
        }
    }

    /// Bone playlist well. The main time aperture stays on `vis_bg`.
    fn playlist_well(&mut self, x: f32, y: f32, w: f32, h: f32) {
        if self.palette.paper_playlist() {
            let rect = self.rect(x, y, w, h);
            self.canvas
                .fill_round(rect, self.s(3.0), self.col(BonePlaylist::WELL));
            self.canvas.stroke_round(
                rect,
                self.s(3.0),
                self.s(1.0),
                self.col(BonePlaylist::BORDER),
            );
        } else {
            self.aperture(x, y, w, h);
        }
    }

    fn studio_main(&mut self, view: &PlaybackView, shaded: bool) {
        self.studio_title("ULM", shaded, true);
        if shaded {
            let title =
                typeface::ellipsize(Face::Sans, &view.title, self.s(8.0), 0.0, self.s(140.0));
            self.word(
                &title,
                44.0,
                2.5,
                8.0,
                self.col(self.palette.ink),
                Face::Sans,
                0.0,
            );
            self.word_right(
                &self.clock(view),
                self.width - 39.0,
                2.5,
                8.0,
                self.col(self.palette.ink),
                Face::Mono,
            );
            return;
        }
        let aperture_w = self.width - 16.0;
        self.aperture(8.0, 18.0, aperture_w, 36.0);
        self.canvas
            .set_clip(Some(self.rect(9.0, 19.0, aperture_w - 2.0, 34.0)));
        self.word(
            &self.clock(view),
            16.0,
            21.0,
            14.0,
            self.col(self.palette.vis_fg),
            Face::Mono,
            0.0,
        );
        let duration = view
            .duration
            .map(format_clock)
            .unwrap_or_else(|| "—".into());
        self.word(
            &format!("/ {duration}"),
            78.0,
            26.0,
            8.0,
            self.col(self.palette.tertiary),
            Face::Mono,
            0.0,
        );
        self.visualizer(view, 16.0, 38.0, 92.0, 12.0);
        let title = typeface::ellipsize(Face::Sans, &view.title, self.s(10.0), 0.0, self.s(140.0));
        self.word(
            &title,
            116.0,
            22.0,
            10.0,
            self.col(self.palette.vis_fg),
            Face::Sans,
            0.0,
        );
        self.word(
            &view.source_line,
            116.0,
            36.0,
            7.5,
            self.col(self.palette.tertiary),
            Face::Sans,
            0.0,
        );
        self.canvas.set_clip(None);
        self.seek(view);
        self.fill(0.0, 73.0, self.width, 43.0, self.col(self.palette.panel));
        self.fill(
            1.0,
            73.0,
            self.width - 2.0,
            0.5,
            self.col(self.palette.line),
        );
        self.transport(view, 77.0);
        self.volume(view);
        self.key("eqwin", 8.0, 97.0, 32.0, 13.0, "EQ", view.eq_visible, false);
        self.key(
            "plwin",
            44.0,
            97.0,
            32.0,
            13.0,
            "PL",
            view.pl_visible,
            false,
        );
        self.key(
            "shuffle",
            80.0,
            97.0,
            32.0,
            13.0,
            "SHF",
            view.shuffle,
            false,
        );
        let repeat = if view.repeat_mode == RepeatMode::One {
            "R1"
        } else {
            "RPT"
        };
        self.key(
            "repeat",
            116.0,
            97.0,
            32.0,
            13.0,
            repeat,
            view.repeat_mode != RepeatMode::Off,
            false,
        );
        self.key(
            "open",
            self.width - 52.0,
            97.0,
            44.0,
            13.0,
            "OPEN",
            false,
            false,
        );
    }

    fn classic_main(&mut self, view: &PlaybackView, shaded: bool) {
        self.fill(
            1.0,
            1.0,
            self.width - 2.0,
            13.0,
            self.col(self.palette.panel),
        );
        self.word(
            "ULM",
            6.0,
            3.0,
            8.0,
            self.col(self.palette.ink),
            Face::Mono,
            0.0,
        );
        self.micro("shade", 236.0, if shaded { "□" } else { "—" });
        self.micro("close", 254.0, "×");
        if shaded {
            self.word(
                &view.title,
                36.0,
                3.0,
                8.0,
                self.col(self.palette.ink),
                Face::Mono,
                0.0,
            );
            self.word(
                &self.clock(view),
                186.0,
                3.0,
                8.0,
                self.col(self.palette.ok),
                Face::Mono,
                0.0,
            );
            return;
        }
        self.fill(8.0, 20.0, 62.0, 16.0, self.col(self.palette.vis_bg));
        self.word(
            &self.clock(view),
            14.0,
            23.0,
            9.0,
            self.col(self.palette.ok),
            Face::Mono,
            0.0,
        );
        self.word(
            &view.title,
            78.0,
            20.0,
            8.0,
            self.col(self.palette.ink),
            Face::Mono,
            0.0,
        );
        self.fill(8.0, 42.0, 76.0, 16.0, self.col(self.palette.vis_bg));
        self.visualizer(view, 9.0, 43.0, 74.0, 14.0);
        self.seek(view);
        self.transport(view, 80.0);
        self.word(
            "VOL",
            154.0,
            78.0,
            7.0,
            self.col(self.palette.muted),
            Face::Sans,
            0.0,
        );
        self.rail(154.0, 90.0, 70.0, view.volume, false);
        self.key(
            "eqwin",
            232.0,
            80.0,
            18.0,
            10.0,
            "EQ",
            view.eq_visible,
            false,
        );
        self.key(
            "plwin",
            252.0,
            80.0,
            18.0,
            10.0,
            "PL",
            view.pl_visible,
            false,
        );
        self.key(
            "shuffle",
            8.0,
            104.0,
            48.0,
            10.0,
            "SHUF",
            view.shuffle,
            false,
        );
        self.key(
            "repeat",
            60.0,
            104.0,
            44.0,
            10.0,
            "RPT",
            view.repeat_mode != RepeatMode::Off,
            false,
        );
        self.key("open", 108.0, 104.0, 32.0, 10.0, "OPEN", false, false);
    }

    fn clock(&self, view: &PlaybackView) -> String {
        if self_remaining(view) {
            if let Some(duration) = view.duration {
                return format!("−{}", format_clock((duration - view.position).max(0.0)));
            }
        }
        format_clock(view.position)
    }

    fn visualizer(&mut self, view: &PlaybackView, x: f32, y: f32, w: f32, h: f32) {
        if view.oscilloscope && !view.scope.is_empty() {
            let color = if self.studio {
                self.col(self.palette.vis_fg)
            } else {
                self.col(self.palette.ok)
            };
            let n = view.scope.len();
            for i in 1..n {
                let x0 = x + w * (i - 1) as f32 / n as f32;
                let x1 = x + w * i as f32 / n as f32;
                let y0 = y + h * 0.5 - view.scope[i - 1].clamp(-1.0, 1.0) * h * 0.4;
                let y1 = y + h * 0.5 - view.scope[i].clamp(-1.0, 1.0) * h * 0.4;
                self.line(x0, y0, x1, y1, 1.0, color);
            }
            return;
        }
        let bars = if view.spectrum.is_empty() {
            vec![0.08; if self.studio { 24 } else { 18 }]
        } else {
            view.spectrum.clone()
        };
        let gap = 1.0;
        let bw = 2.0;
        let fg = if self.studio {
            self.col(self.palette.vis_fg)
        } else {
            self.col(self.palette.ok)
        };
        for (i, value) in bars.iter().enumerate() {
            let bx = x + i as f32 * (bw + gap);
            if bx + bw > x + w {
                break;
            }
            let bh = (value.clamp(0.0, 1.0) * h).max(1.0).min(h);
            self.fill(bx, y + h - bh, bw, bh, fg);
            if self.studio {
                let peak = view.peaks.get(i).copied().unwrap_or(*value).clamp(0.0, 1.0);
                if peak > 0.04 {
                    let py = y + h - (peak * h).min(h) - 2.0;
                    self.fill(bx, py.max(y), bw, 1.0, self.col(self.palette.accent));
                }
            }
        }
    }

    fn seek(&mut self, view: &PlaybackView) {
        let duration = view.duration.unwrap_or(0.001).max(0.001);
        let t = (view.position / duration).clamp(0.0, 1.0) as f32;
        let width = self.width - 16.0;
        if self.studio {
            self.fill(8.0, 63.0, width, 2.0, self.col(self.palette.line));
            self.fill(8.0, 63.0, width * t, 2.0, self.col(self.palette.ink));
            let tick = self.col(self.palette.muted);
            for mark in [0.0, 0.25, 0.5, 0.75, 1.0] {
                let x = 8.0 + width * mark;
                self.fill(x, 66.0, 0.5, 1.5, tick);
            }
            let knob_x = 8.0 + (width - 6.0) * t;
            let rect = self.rect(knob_x, 60.0, 6.0, 10.0);
            self.canvas
                .fill_round(rect, self.s(1.5), self.col(self.palette.key));
            self.canvas.stroke_round(
                rect,
                self.s(1.5),
                self.hair(),
                self.col(self.palette.key_line),
            );
            self.fill(knob_x + 2.5, 62.0, 1.0, 6.0, self.col(self.palette.accent));
        } else {
            self.fill(8.0, 66.0, width, 3.0, self.col(self.palette.panel));
            self.fill(8.0, 66.0, width * t, 3.0, self.col(self.palette.ink));
            self.fill(
                8.0 + (width - 7.0) * t,
                63.0,
                7.0,
                9.0,
                self.col(self.palette.ink),
            );
        }
    }

    fn transport(&mut self, view: &PlaybackView, y: f32) {
        self.transport_key("prev", 8.0, y, Icon::Prev, false, false);
        self.transport_key(
            "play",
            36.0,
            y,
            Icon::Play,
            true,
            view.state == PlayState::Playing,
        );
        self.transport_key(
            "pause",
            64.0,
            y,
            Icon::Pause,
            false,
            view.state == PlayState::Paused,
        );
        self.transport_key("stop", 92.0, y, Icon::Stop, false, false);
        self.transport_key("next", 120.0, y, Icon::Next, false, false);
    }

    fn transport_key(
        &mut self,
        id: &'static str,
        x: f32,
        y: f32,
        icon: Icon,
        play: bool,
        active: bool,
    ) {
        let pressed = self.pointer.pressed == Some(id);
        let hovered = self.pointer.hovered == Some(id) && !pressed;
        let inset = if pressed {
            self.hair() / self.scale
        } else {
            0.0
        };
        let rect = self.rect(x + inset, y + inset, 24.0 - inset * 2.0, 16.0 - inset * 2.0);
        let (bg, ink) = if play {
            (
                if pressed {
                    self.col(self.palette.pressed)
                } else {
                    self.col(self.palette.accent)
                },
                if pressed {
                    self.col(self.palette.ink)
                } else {
                    self.col(self.palette.canvas)
                },
            )
        } else if pressed || hovered {
            (self.col(self.palette.pressed), self.col(self.palette.ink))
        } else if active {
            (self.col(self.palette.ink), self.col(self.palette.canvas))
        } else if self.studio {
            (self.col(self.palette.key), self.col(self.palette.ink))
        } else {
            (self.col(self.palette.panel), self.col(self.palette.ink))
        };
        let radius = if self.studio { self.s(2.5) } else { 0.0 };
        self.canvas.fill_round(rect, radius, bg);
        let stroke = if play {
            self.col(self.palette.accent)
        } else if self.studio {
            self.col(self.palette.key_line)
        } else {
            self.col(self.palette.ink)
        };
        self.canvas.stroke_round(rect, radius, self.hair(), stroke);
        self.icon(icon, x + inset, y + inset, ink);
    }

    fn icon(&mut self, icon: Icon, x: f32, y: f32, color: Color) {
        let bar = if self.studio { 1.25 } else { 1.0 };
        match icon {
            Icon::Prev => {
                self.fill(x + 7.0, y + 4.5, bar, 7.0, color);
                self.triangle(self.s(x + 16.0), self.s(y + 8.0), -1.0, color);
            }
            Icon::Play => self.triangle(self.s(x + 9.5), self.s(y + 8.0), 1.0, color),
            Icon::Pause => {
                self.fill(x + 8.0, y + 4.5, bar, 7.0, color);
                self.fill(x + 14.0, y + 4.5, bar, 7.0, color);
            }
            Icon::Stop => self.fill(x + 8.5, y + 4.5, 7.0, 7.0, color),
            Icon::Next => {
                self.triangle(self.s(x + 8.0), self.s(y + 8.0), 1.0, color);
                self.fill(x + 16.0, y + 4.5, bar, 7.0, color);
            }
        }
    }

    fn triangle(&mut self, x: f32, cy: f32, dir: f32, color: Color) {
        let dy = self.s(3.5);
        let dx = self.s(6.0) * dir;
        self.canvas
            .fill_tri(x, cy - dy, x + dx, cy, x, cy + dy, color);
    }

    fn volume(&mut self, view: &PlaybackView) {
        self.word(
            "VOL",
            156.0,
            76.0,
            6.5,
            self.col(self.palette.muted),
            Face::Sans,
            0.6,
        );
        let pct = format!("{}%", (view.volume * 100.0).round() as i32);
        self.word_right(
            &pct,
            self.width - 8.0,
            76.0,
            6.5,
            self.col(self.palette.muted),
            Face::Mono,
        );
        self.rail(156.0, 88.0, 111.0, view.volume, true);
    }

    fn rail(&mut self, x: f32, y: f32, w: f32, amount: f32, studio_knob: bool) {
        let t = amount.clamp(0.0, 1.0);
        self.fill(x, y, w, 2.0, self.col(self.palette.line));
        self.fill(x, y, w * t, 2.0, self.col(self.palette.ink));
        if studio_knob {
            let knob_x = x + (w - 5.0) * t;
            let rect = self.rect(knob_x, y - 3.5, 5.0, 9.0);
            self.canvas
                .fill_round(rect, self.s(1.5), self.col(self.palette.key));
            self.canvas.stroke_round(
                rect,
                self.s(1.5),
                self.hair(),
                self.col(self.palette.key_line),
            );
            self.fill(knob_x + 2.0, y - 1.5, 1.0, 5.0, self.col(self.palette.ink));
        } else {
            self.fill(
                x + (w - 7.0) * t,
                y - 3.0,
                7.0,
                8.0,
                self.col(self.palette.ink),
            );
        }
    }

    fn equalizer_body(&mut self, view: &PlaybackView) {
        if self.studio {
            let tertiary = self.col(self.palette.tertiary);
            self.word("+12", 6.0, 20.0, 6.0, tertiary, Face::Mono, 0.0);
            self.word("0", 10.0, 50.0, 6.0, tertiary, Face::Mono, 0.0);
            self.word("-12", 6.0, 80.0, 6.0, tertiary, Face::Mono, 0.0);
        }
        let origin = if self.studio { 28.0 } else { 12.0 };
        let span = if self.studio { 239.0 } else { 252.0 };
        let rule = if self.studio { 0.5 } else { 1.0 };
        self.fill(origin, 54.0, span, rule, self.col(self.palette.line));
        let pitch = if self.studio { 21.0 } else { 24.0 };
        let start = if self.studio { 28.0 } else { 10.0 };
        let curve = if self.studio {
            self.col(self.palette.accent)
        } else {
            self.col(self.palette.ok)
        };
        for i in 1..view.gains.len() {
            let x0 = start + i as f32 * pitch + 7.0;
            let y0 = slider_center_y(view.gains[i]);
            if i > 1 {
                let x1 = start + (i as f32 - 1.0) * pitch + 7.0;
                let y1 = slider_center_y(view.gains[i - 1]);
                self.line(x1, y1, x0, y0, 1.0, curve);
            }
        }
        let labels = [
            "PRE", "60", "170", "310", "600", "1k", "3k", "6k", "12k", "14k", "16k",
        ];
        for (i, label) in labels.iter().enumerate() {
            let x = start + i as f32 * pitch;
            self.slider(x, view.gains[i], i == 0);
            if self.studio {
                self.word_center(
                    label,
                    x - 4.0,
                    96.0,
                    22.0,
                    12.0,
                    7.0,
                    self.col(self.palette.muted),
                    Face::Mono,
                );
            } else {
                self.word(
                    label,
                    x,
                    97.0,
                    6.0,
                    self.col(self.palette.muted),
                    Face::Mono,
                    0.0,
                );
            }
        }
    }

    fn slider(&mut self, x: f32, db: f32, preamp: bool) {
        self.fill(x + 6.0, 22.0, 2.0, 64.0, self.col(self.palette.panel));
        let track = self.rect(x + 6.0, 22.0, 2.0, 64.0);
        self.canvas
            .stroke_round(track, 0.0, self.hair(), self.col(self.palette.line));
        for tick in 0..5 {
            let rule = if self.studio { 0.5 } else { 1.0 };
            self.fill(
                x + 3.0,
                22.0 + tick as f32 * 16.0,
                8.0,
                rule,
                self.col(self.palette.line),
            );
        }
        let t = ((db + 12.0) / 24.0).clamp(0.0, 1.0);
        let y = 22.0 + (1.0 - t) * 56.0;
        let rect = self.rect(x, y, 14.0, 8.0);
        if self.studio {
            self.canvas
                .fill_round(rect, self.s(2.0), self.col(self.palette.key));
            self.canvas.stroke_round(
                rect,
                self.s(2.0),
                self.hair(),
                self.col(self.palette.key_line),
            );
            let notch = if preamp {
                self.col(self.palette.accent)
            } else {
                self.col(self.palette.ink)
            };
            self.fill(x + 2.0, y + 3.4, 10.0, 1.25, notch);
        } else {
            self.canvas.fill_rect(rect, self.col(self.palette.ink));
        }
    }

    fn playlist_body(&mut self, view: &PlaybackView, height: f32) {
        let list_top = 18.0;
        let deck_top = height - 24.0;
        let list_h = deck_top - list_top - 4.0;
        self.playlist_well(8.0, list_top, self.width - 16.0, list_h);
        let paper = self.palette.paper_playlist();
        if view.rows.is_empty() {
            let message = if self.studio {
                "Drop files or press Open"
            } else {
                "DROP FILES OR PRESS OPEN"
            };
            let empty = if paper {
                BonePlaylist::META
            } else if self.studio {
                self.palette.playlist_normal
            } else {
                self.palette.muted
            };
            self.word(
                message,
                16.0,
                28.0,
                if self.studio { 9.0 } else { 8.0 },
                self.col(empty),
                Face::Sans,
                0.0,
            );
        } else {
            let visible = ((list_h - 4.0) / CompactMetrics::PLAYLIST_ROW as f32).floor() as usize;
            let shown = visible.min(view.rows.len());
            for i in 0..shown {
                let y = 20.0 + i as f32 * CompactMetrics::PLAYLIST_ROW as f32;
                let current = view.current == Some(i);
                let selected = view.selected == Some(i);
                if paper && current {
                    self.fill(
                        10.0,
                        y,
                        self.width - 20.0,
                        12.0,
                        self.col(BonePlaylist::PLAYING),
                    );
                } else if paper && selected {
                    self.fill(
                        10.0,
                        y,
                        self.width - 20.0,
                        12.0,
                        self.col(BonePlaylist::SELECTED),
                    );
                } else if selected || (self.studio && current) {
                    self.fill(
                        10.0,
                        y,
                        self.width - 20.0,
                        12.0,
                        self.col(self.palette.playlist_selected),
                    );
                }
                if current && self.studio {
                    let mark = if paper {
                        BonePlaylist::MARK
                    } else {
                        self.palette.accent
                    };
                    self.fill(10.0, y + 1.0, 2.0, 10.0, self.col(mark));
                }
                if self.studio && i + 1 < shown {
                    let rule = if paper {
                        BonePlaylist::RULE
                    } else {
                        crate::palette::Rgb::hex(0x262624)
                    };
                    self.fill(12.0, y + 12.0, self.width - 24.0, 0.5, self.col(rule));
                }
                let color = if paper {
                    self.col(BonePlaylist::TITLE)
                } else if selected || current {
                    self.col(self.palette.playlist_current)
                } else {
                    self.col(self.palette.playlist_normal)
                };
                let index_color = if paper {
                    self.col(BonePlaylist::META)
                } else {
                    color
                };
                let duration_color = if paper && current {
                    self.col(BonePlaylist::TITLE)
                } else if paper {
                    self.col(BonePlaylist::META)
                } else {
                    self.col(self.palette.tertiary)
                };
                if self.studio {
                    let duration = view.rows[i]
                        .duration_secs
                        .map(format_clock)
                        .unwrap_or_else(|| "—".into());
                    let duration_w =
                        typeface::measure(Face::Mono, &duration, self.s(8.0), 0.0) / self.scale;
                    let title_max = (self.width - 16.0) - 32.0 - duration_w - 10.0;
                    let title = typeface::ellipsize(
                        Face::Sans,
                        &view.rows[i].title,
                        self.s(9.0),
                        0.0,
                        self.s(title_max.max(8.0)),
                    );
                    self.word(
                        &format!("{}", i + 1),
                        16.0,
                        y + 1.5,
                        9.0,
                        index_color,
                        Face::Mono,
                        0.0,
                    );
                    self.word(&title, 32.0, y + 1.5, 9.0, color, Face::Sans, 0.0);
                    self.word_right(
                        &duration,
                        self.width - 16.0,
                        y + 1.5,
                        8.0,
                        duration_color,
                        Face::Mono,
                    );
                } else {
                    self.word(
                        &format!("{}  {}", i + 1, view.rows[i].title),
                        12.0,
                        y + 2.0,
                        7.0,
                        color,
                        Face::Mono,
                        0.0,
                    );
                }
            }
        }
        if self.studio {
            self.fill(
                0.0,
                deck_top,
                self.width,
                height - deck_top,
                self.col(self.palette.panel),
            );
        }
        let rule = if self.studio { 0.5 } else { 1.0 };
        self.fill(
            1.0,
            deck_top,
            self.width - 2.0,
            rule,
            self.col(self.palette.line),
        );
        let key_h = if self.studio { 13.0 } else { 12.0 };
        let key_w = if self.studio { 32.0 } else { 28.0 };
        let y = height - 18.0;
        self.key("add", 8.0, y, key_w, key_h, "ADD", false, false);
        self.key(
            "rem",
            if self.studio { 44.0 } else { 40.0 },
            y,
            key_w,
            key_h,
            "REM",
            false,
            false,
        );
        self.key(
            "clear",
            if self.studio { 80.0 } else { 72.0 },
            y,
            key_w,
            key_h,
            "CLR",
            false,
            false,
        );
        let known: Vec<f64> = view
            .rows
            .iter()
            .filter_map(|row| row.duration_secs)
            .filter(|secs| *secs >= 0.0)
            .collect();
        let total = if known.is_empty() {
            "--:--".into()
        } else {
            format_clock(known.iter().sum())
        };
        if self.studio {
            self.word_right(
                &total,
                self.width - 8.0,
                height - 16.0,
                9.0,
                self.col(self.palette.ink),
                Face::Mono,
            );
        } else {
            self.word(
                &total,
                220.0,
                height - 16.0,
                8.0,
                self.col(self.palette.ok),
                Face::Mono,
                0.0,
            );
        }
    }

    fn line(&mut self, x0: f32, y0: f32, x1: f32, y1: f32, width: f32, color: Color) {
        let steps = (self.s(x1 - x0).hypot(self.s(y1 - y0))).ceil().max(1.0) as i32;
        let stroke = self.s(width).max(1.0);
        for step in 0..=steps {
            let t = step as f32 / steps as f32;
            let x = self.s(x0 + (x1 - x0) * t) - stroke * 0.5;
            let y = self.s(y0 + (y1 - y0) * t) - stroke * 0.5;
            self.canvas.fill_rect(
                Rect {
                    x,
                    y,
                    w: stroke,
                    h: stroke,
                },
                color,
            );
        }
    }
}

fn self_remaining(view: &PlaybackView) -> bool {
    view.show_remaining
}

fn slider_center_y(db: f32) -> f32 {
    let t = ((db + 12.0) / 24.0).clamp(0.0, 1.0);
    22.0 + (1.0 - t) * 56.0 + 4.0
}

enum Icon {
    Prev,
    Play,
    Pause,
    Stop,
    Next,
}

/// Settings dialog contents.
#[derive(Clone, Debug)]
pub struct SettingsModel {
    /// Integer scale.
    pub scale: IntegerScale,
    /// Appearance mode.
    pub appearance: Appearance,
    /// Active skin name.
    pub skin_name: String,
    /// 0 off, 1 track, 2 album.
    pub replay_gain: i32,
    /// Gapless hand-off.
    pub gapless: bool,
    /// Follow SMTC when idle.
    pub follow: bool,
    /// Optional companion note.
    pub note: String,
    /// Output description.
    pub output: String,
}

const SETTINGS_W: f32 = 420.0;
const SETTINGS_H: f32 = 700.0;

/// Click targets in the settings window, logical pixels.
pub fn hit_settings(x: f32, y: f32) -> Option<&'static str> {
    for &(id, rx, ry, rw, rh) in SETTINGS_HITS {
        if x >= rx && y >= ry && x < rx + rw && y < ry + rh {
            return Some(id);
        }
    }
    None
}

const SETTINGS_HITS: &[(&str, f32, f32, f32, f32)] = &[
    ("scale-1", 36.0, 112.0, 168.0, 28.0),
    ("scale-2", 212.0, 112.0, 168.0, 28.0),
    ("bone", 36.0, 196.0, 348.0, 28.0),
    ("charcoal", 36.0, 228.0, 348.0, 28.0),
    ("auto", 36.0, 260.0, 348.0, 28.0),
    ("load-skin", 36.0, 296.0, 348.0, 28.0),
    ("rg-0", 36.0, 388.0, 110.0, 28.0),
    ("rg-1", 154.0, 388.0, 110.0, 28.0),
    ("rg-2", 272.0, 388.0, 112.0, 28.0),
    ("gapless", 36.0, 424.0, 348.0, 28.0),
    ("follow", 36.0, 456.0, 348.0, 28.0),
];

/// Paint the settings window.
pub fn render_settings(model: &SettingsModel, scale: IntegerScale) -> Canvas {
    let palette = SkinPalette::bone();
    let background = Color::from_rgb(palette.canvas);
    let mut paint = Paint::new(&palette, scale, Pointer::default(), SETTINGS_W, SETTINGS_H);
    paint.canvas.fill(background);
    paint.word(
        "Ulm",
        24.0,
        24.0,
        20.0,
        paint.col(palette.ink),
        Face::Sans,
        0.0,
    );
    paint.word(
        "Compact local player",
        24.0,
        52.0,
        12.0,
        paint.col(palette.tertiary),
        Face::Sans,
        0.0,
    );
    paint.section("WINDOW", 84.0, 104.0, 52.0);
    paint.choice("1×", 36.0, 112.0, 168.0, model.scale == IntegerScale::One);
    paint.choice("2×", 212.0, 112.0, 168.0, model.scale == IntegerScale::Two);
    paint.section("APPEARANCE", 168.0, 188.0, 148.0);
    paint.choice(
        "Ulm Studio (Bone)",
        36.0,
        196.0,
        348.0,
        model.appearance == Appearance::Bone,
    );
    paint.choice(
        "Ulm Studio (Charcoal)",
        36.0,
        228.0,
        348.0,
        model.appearance == Appearance::Charcoal,
    );
    paint.choice(
        "Auto (Match Windows)",
        36.0,
        260.0,
        348.0,
        model.appearance == Appearance::Auto,
    );
    paint.choice("Load .wsz / ulm-skin…", 36.0, 296.0, 348.0, false);
    paint.word(
        &model.skin_name,
        48.0,
        332.0,
        11.0,
        paint.col(palette.muted),
        Face::Sans,
        0.0,
    );
    paint.section("PLAYBACK", 360.0, 380.0, 168.0);
    paint.choice("Off", 36.0, 388.0, 110.0, model.replay_gain == 0);
    paint.choice("Track", 154.0, 388.0, 110.0, model.replay_gain == 1);
    paint.choice("Album", 272.0, 388.0, 112.0, model.replay_gain == 2);
    paint.choice(
        if model.gapless {
            "Gapless  ·  On"
        } else {
            "Gapless  ·  Off"
        },
        36.0,
        424.0,
        348.0,
        model.gapless,
    );
    paint.choice(
        if model.follow {
            "Follow external media when idle"
        } else {
            "External media  ·  Off"
        },
        36.0,
        456.0,
        348.0,
        model.follow,
    );
    let note = if model.note.is_empty() {
        model.output.clone()
    } else {
        format!("{}   {}", model.output, model.note)
    };
    paint.word(
        &note,
        40.0,
        496.0,
        11.0,
        paint.col(palette.muted),
        Face::Sans,
        0.0,
    );
    paint.section("KEYBOARD", 560.0, 580.0, 96.0);
    let shortcuts = [
        ("Space", "Play / pause"),
        ("Z X C V B", "Previous, play, pause, stop, next"),
        ("← →  ↑ ↓", "Seek  ·  volume"),
        ("Alt+W G E", "Main, equalizer, playlist"),
        ("Ctrl+O L K", "Open files, folder, skin"),
        ("Ctrl+D", "Toggle 1× / 2×"),
    ];
    for (i, (key, action)) in shortcuts.iter().enumerate() {
        let y = 592.0 + i as f32 * 12.0;
        paint.word(key, 40.0, y, 11.0, paint.col(palette.ink), Face::Mono, 0.0);
        paint.word(
            action,
            160.0,
            y,
            11.0,
            paint.col(palette.muted),
            Face::Sans,
            0.0,
        );
    }
    paint.canvas
}

impl Paint<'_> {
    fn section(&mut self, title: &str, label_y: f32, panel_y: f32, panel_h: f32) {
        self.word(
            title,
            24.0,
            label_y,
            11.0,
            self.col(self.palette.tertiary),
            Face::Sans,
            0.8,
        );
        let rect = self.rect(24.0, panel_y, SETTINGS_W - 48.0, panel_h);
        self.canvas
            .fill_round(rect, self.s(8.0), self.col(self.palette.panel));
        self.canvas
            .stroke_round(rect, self.s(8.0), self.hair(), self.col(self.palette.line));
    }

    fn choice(&mut self, label: &str, x: f32, y: f32, w: f32, active: bool) {
        let rect = self.rect(x, y, w, 28.0);
        let bg = if active {
            self.col(self.palette.ink)
        } else {
            self.col(self.palette.key)
        };
        let fg = if active {
            self.col(self.palette.canvas)
        } else {
            self.col(self.palette.ink)
        };
        self.canvas.fill_round(rect, self.s(6.0), bg);
        self.canvas.stroke_round(
            rect,
            self.s(6.0),
            self.hair(),
            self.col(self.palette.key_line),
        );
        self.word(label, x + 12.0, y + 8.0, 12.0, fg, Face::Sans, 0.0);
    }
}

/// Stacked tower used by the Windows proof and by tests.
pub fn render_tower(
    palette: &SkinPalette,
    view: &PlaybackView,
    playlist_height: f64,
    scale: IntegerScale,
) -> Canvas {
    let main = render_main(
        palette,
        view,
        false,
        DockedEdges {
            bottom: true,
            ..DockedEdges::NONE
        },
        scale,
        Pointer::default(),
    );
    let eq = render_equalizer(
        palette,
        view,
        false,
        DockedEdges {
            top: true,
            bottom: true,
            ..DockedEdges::NONE
        },
        scale,
        Pointer::default(),
    );
    let playlist = render_playlist(
        palette,
        view,
        CompactMetrics::WIDTH,
        playlist_height,
        false,
        DockedEdges {
            top: true,
            ..DockedEdges::NONE
        },
        scale,
        Pointer::default(),
    );
    let width = main.width.max(eq.width).max(playlist.width);
    let height = main.height + eq.height + playlist.height;
    let mut out = Canvas::new(width, height);
    out.blit(0, 0, &main);
    out.blit(0, main.height as i32, &eq);
    out.blit(0, (main.height + eq.height) as i32, &playlist);
    out
}

/// Factory presets shown in the equalizer menu. Names match `ulm-dsp`.
pub const PRESETS: [&str; 10] = [
    "Flat",
    "Rock",
    "Pop",
    "Jazz",
    "Classical",
    "Bass",
    "Treble",
    "Vocal",
    "Electronic",
    "Acoustic",
];

#[cfg(test)]
mod tests {
    use super::*;
    use crate::palette::Rgb;

    fn demo() -> PlaybackView {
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
                0.25, 0.45, 0.72, 0.55, 0.32, 0.2, 0.48, 0.6, 0.28, 0.16, 0.12, 0.22,
            ],
            peaks: vec![
                0.4, 0.62, 0.9, 0.7, 0.45, 0.3, 0.6, 0.75, 0.4, 0.24, 0.18, 0.3,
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

    fn row(title: &str, secs: f64) -> PlaylistRow {
        PlaylistRow {
            title: title.into(),
            duration_secs: Some(secs),
        }
    }

    #[test]
    fn tower_pixels_use_studio_tokens() {
        let bone = render_tower(&SkinPalette::bone(), &demo(), 232.0, IntegerScale::Two);
        assert_eq!(bone.width, 550);
        assert_eq!(bone.height, (116 + 116 + 232) * 2);
        let face = bone.get(8, 8);
        assert_eq!((face.r, face.g, face.b), (0xF3, 0xF1, 0xEC));
        let aperture = bone.get(40, 50);
        assert_eq!((aperture.r, aperture.g, aperture.b), (0x11, 0x11, 0x11));
        let mut play = false;
        for y in (77 * 2)..(90 * 2) {
            for x in (36 * 2)..(58 * 2) {
                let pixel = bone.get(x, y);
                if pixel.r > 180 && pixel.g < 120 && pixel.b < 80 {
                    play = true;
                }
            }
        }
        assert!(play, "play cap should be vermilion");
        let below = bone.get(6, 116 * 2 + 8);
        assert_eq!(
            (below.r, below.g, below.b),
            (0xF3, 0xF1, 0xEC),
            "the lower window keeps its faceplate where the top rule is collapsed, got {below:?}"
        );
        let playlist_top = (116 + 116) * 2;
        let well = bone.get(80, playlist_top + 200);
        assert_eq!(
            (well.r, well.g, well.b),
            (0xEA, 0xE6, 0xDC),
            "bone playlist well is warm paper, got {well:?}"
        );
        let readout = bone.get(40, 50);
        assert_eq!(
            (readout.r, readout.g, readout.b),
            (0x11, 0x11, 0x11),
            "the time aperture stays dark"
        );
        let charcoal = render_tower(&SkinPalette::charcoal(), &demo(), 232.0, IntegerScale::One);
        assert_eq!(charcoal.get(3, 30).r, Rgb::hex(0x1A1A19).r);
        assert!(hit_settings(40.0, 200.0) == Some("bone"));
    }
}
