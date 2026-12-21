//! Compact window geometry shared by the Win32 shell and Linux tests.
//!
//! Coordinates are whatever the caller stores. [`docked_edges`] takes `y_up`
//! so AppKit (origin bottom-left) and Win32 (origin top-left) share the math.
//! Snap threshold is 10 logical pixels.

/// Compact window identity.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum CompactWindowId {
    /// Transport window.
    Main,
    /// Equalizer.
    Equalizer,
    /// Playlist editor.
    Playlist,
}

impl CompactWindowId {
    /// Stable order used when rebuilding dock links.
    pub const ALL: [CompactWindowId; 3] = [
        CompactWindowId::Main,
        CompactWindowId::Equalizer,
        CompactWindowId::Playlist,
    ];
}

/// Axis-aligned rectangle. Origin is the caller's.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LogicalRect {
    /// Origin x.
    pub x: f64,
    /// Origin y.
    pub y: f64,
    /// Width.
    pub width: f64,
    /// Height.
    pub height: f64,
}

impl LogicalRect {
    /// Construct a rectangle.
    pub const fn new(x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            x,
            y,
            width,
            height,
        }
    }

    /// Left / top depending on axis direction.
    pub fn min_x(self) -> f64 {
        self.x
    }

    /// Top or bottom, whichever is the origin edge.
    pub fn min_y(self) -> f64 {
        self.y
    }

    /// Opposite x edge.
    pub fn max_x(self) -> f64 {
        self.x + self.width
    }

    /// Opposite y edge.
    pub fn max_y(self) -> f64 {
        self.y + self.height
    }

    /// Translate without changing size.
    pub fn offset(self, dx: f64, dy: f64) -> Self {
        Self {
            x: self.x + dx,
            y: self.y + dy,
            ..self
        }
    }
}

/// Integer skin scale. Skins are authored at 1×.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IntegerScale {
    /// Native logical pixels.
    One = 1,
    /// Double size.
    Two = 2,
}

impl IntegerScale {
    /// Multiplier.
    pub fn factor(self) -> f64 {
        self as i32 as f64
    }

    /// Swap 1× and 2×.
    pub fn toggle(self) -> Self {
        match self {
            IntegerScale::One => IntegerScale::Two,
            IntegerScale::Two => IntegerScale::One,
        }
    }

    /// Pick a crisp scale from a monitor DPI.
    ///
    /// 150% (144 DPI) and above render at 2×. Fractional skin scales are not used.
    pub fn from_dpi(dpi: u32) -> Self {
        if dpi >= 144 {
            IntegerScale::Two
        } else {
            IntegerScale::One
        }
    }
}

/// Shared compact metrics at 1×.
pub struct CompactMetrics;

impl CompactMetrics {
    /// Main and EQ width. Also the playlist minimum width. 11 × 25.
    pub const WIDTH: f64 = 275.0;
    /// Main and EQ height, and the playlist minimum height. 4 × 29.
    pub const HEIGHT: f64 = 116.0;
    /// Shade strip.
    pub const SHADE_HEIGHT: f64 = 14.0;
    /// Magnetic snap distance.
    pub const SNAP: f64 = 10.0;
    /// Playlist row pitch.
    pub const PLAYLIST_ROW: f64 = 13.0;
    /// Playlist width quantum. 275 sits on this grid.
    pub const PLAYLIST_WIDTH_STEP: f64 = 25.0;
    /// Playlist height quantum. 116 and 232 sit on this grid.
    pub const PLAYLIST_HEIGHT_STEP: f64 = 29.0;
    /// Default playlist height: 8 × 29.
    pub const PLAYLIST_DEFAULT_HEIGHT: f64 = 232.0;
}

/// Size of a compact window after shade and integer scale.
pub fn scaled_window_size(
    shaded: bool,
    playlist_width: f64,
    playlist_height: f64,
    is_playlist: bool,
    scale: IntegerScale,
) -> (f64, f64) {
    let logical_w = if is_playlist {
        playlist_width.max(CompactMetrics::WIDTH)
    } else {
        CompactMetrics::WIDTH
    };
    let logical_h = if shaded {
        CompactMetrics::SHADE_HEIGHT
    } else if is_playlist {
        playlist_height.max(CompactMetrics::HEIGHT)
    } else {
        CompactMetrics::HEIGHT
    };
    (logical_w * scale.factor(), logical_h * scale.factor())
}

/// Snap `moving` to `others` and an optional screen work area.
pub fn snap_rect(
    moving: LogicalRect,
    others: &[LogicalRect],
    screen: Option<LogicalRect>,
    threshold: f64,
) -> LogicalRect {
    let mut result = moving;
    let mut best_dx = threshold + 1.0;
    let mut best_dy = threshold + 1.0;
    let mut snapped_x = result.x;
    let mut snapped_y = result.y;

    let mut consider_x = |candidate: f64, delta: f64| {
        let mag = delta.abs();
        if mag <= threshold && mag < best_dx {
            best_dx = mag;
            snapped_x = candidate;
        }
    };
    let mut consider_y = |candidate: f64, delta: f64| {
        let mag = delta.abs();
        if mag <= threshold && mag < best_dy {
            best_dy = mag;
            snapped_y = candidate;
        }
    };

    let mut targets: Vec<LogicalRect> = others.to_vec();
    if let Some(screen) = screen {
        targets.push(screen);
    }
    for other in targets {
        consider_x(other.min_x(), moving.min_x() - other.min_x());
        consider_x(other.max_x() - moving.width, moving.max_x() - other.max_x());
        consider_x(other.max_x(), moving.min_x() - other.max_x());
        consider_x(other.min_x() - moving.width, moving.max_x() - other.min_x());

        consider_y(other.min_y(), moving.min_y() - other.min_y());
        consider_y(
            other.max_y() - moving.height,
            moving.max_y() - other.max_y(),
        );
        consider_y(other.max_y(), moving.min_y() - other.max_y());
        consider_y(
            other.min_y() - moving.height,
            moving.max_y() - other.min_y(),
        );
    }

    if best_dx <= threshold {
        result.x = snapped_x;
    }
    if best_dy <= threshold {
        result.y = snapped_y;
    }
    result
}

/// Where the child sits relative to the parent.
///
/// The names match the macOS shell. With a top-left origin, [`DockEdge::Bottom`]
/// is the child visually below the parent.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DockEdge {
    /// Child sits to the left of the parent.
    Left,
    /// Child sits to the right of the parent.
    Right,
    /// Child sits on the parent's minimum-Y side.
    Top,
    /// Child sits on the parent's maximum-Y side.
    Bottom,
}

/// A dock link.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DockLink {
    /// Window the child is attached to.
    pub parent: CompactWindowId,
    /// Attached window.
    pub child: CompactWindowId,
    /// Which edge of the child touches the parent.
    pub edge: DockEdge,
}

/// If two rects share an edge within `threshold`, return the child's dock edge.
pub fn dock_edge_if_snapped(
    parent: LogicalRect,
    child: LogicalRect,
    threshold: f64,
) -> Option<DockEdge> {
    let overlap_x = parent.max_x().min(child.max_x()) - parent.min_x().max(child.min_x());
    let overlap_y = parent.max_y().min(child.max_y()) - parent.min_y().max(child.min_y());
    if (child.min_x() - parent.max_x()).abs() <= threshold && overlap_y > 0.0 {
        return Some(DockEdge::Right);
    }
    if (child.max_x() - parent.min_x()).abs() <= threshold && overlap_y > 0.0 {
        return Some(DockEdge::Left);
    }
    if (child.min_y() - parent.max_y()).abs() <= threshold && overlap_x > 0.0 {
        return Some(DockEdge::Bottom);
    }
    if (child.max_y() - parent.min_y()).abs() <= threshold && overlap_x > 0.0 {
        return Some(DockEdge::Top);
    }
    None
}

/// Place `child` flush against `parent` on `edge`, keeping the child's size.
pub fn docked_rect(parent: LogicalRect, child: LogicalRect, edge: DockEdge) -> LogicalRect {
    match edge {
        DockEdge::Right => LogicalRect::new(parent.max_x(), child.y, child.width, child.height),
        DockEdge::Left => LogicalRect::new(
            parent.min_x() - child.width,
            child.y,
            child.width,
            child.height,
        ),
        DockEdge::Bottom => LogicalRect::new(child.x, parent.max_y(), child.width, child.height),
        DockEdge::Top => LogicalRect::new(
            child.x,
            parent.min_y() - child.height,
            child.width,
            child.height,
        ),
    }
}

/// Visual edges that sit flush against another window.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct DockedEdges {
    /// Visual top.
    pub top: bool,
    /// Visual bottom.
    pub bottom: bool,
    /// Visual left.
    pub left: bool,
    /// Visual right.
    pub right: bool,
}

impl DockedEdges {
    /// No collapsed edges.
    pub const NONE: DockedEdges = DockedEdges {
        top: false,
        bottom: false,
        left: false,
        right: false,
    };
}

/// Detect which visual edges of `rect` sit flush against `others`.
pub fn docked_edges(
    rect: LogicalRect,
    others: &[LogicalRect],
    threshold: f64,
    y_up: bool,
) -> DockedEdges {
    let mut edges = DockedEdges::NONE;
    for other in others {
        let overlap_x = rect.max_x().min(other.max_x()) - rect.min_x().max(other.min_x());
        let overlap_y = rect.max_y().min(other.max_y()) - rect.min_y().max(other.min_y());
        if overlap_y > 0.0 {
            if (rect.min_x() - other.max_x()).abs() <= threshold {
                edges.left = true;
            }
            if (rect.max_x() - other.min_x()).abs() <= threshold {
                edges.right = true;
            }
        }
        if overlap_x > 0.0 {
            let min_touches_other_max = (rect.min_y() - other.max_y()).abs() <= threshold;
            let max_touches_other_min = (rect.max_y() - other.min_y()).abs() <= threshold;
            if y_up {
                if min_touches_other_max {
                    edges.bottom = true;
                }
                if max_touches_other_min {
                    edges.top = true;
                }
            } else {
                if min_touches_other_max {
                    edges.top = true;
                }
                if max_touches_other_min {
                    edges.bottom = true;
                }
            }
        }
    }
    edges
}

/// Windows that should follow `leader` through the undirected dock graph.
pub fn dock_followers(leader: CompactWindowId, links: &[DockLink]) -> Vec<CompactWindowId> {
    let mut seen = vec![leader];
    let mut queue = vec![leader];
    let mut followers = Vec::new();
    while let Some(current) = queue.first().copied() {
        queue.remove(0);
        for link in links {
            if link.parent != current && link.child != current {
                continue;
            }
            let other = if link.parent == current {
                link.child
            } else {
                link.parent
            };
            if !seen.contains(&other) {
                seen.push(other);
                followers.push(other);
                queue.push(other);
            }
        }
    }
    followers
}

/// Snap playlist size onto the 25×29 grid.
///
/// Width never goes below 275. Height never goes below 116.
/// 275 = 11×25, 116 = 4×29, and the default 232 = 8×29.
pub fn snap_playlist_size(width: f64, height: f64) -> (f64, f64) {
    let w =
        (width / CompactMetrics::PLAYLIST_WIDTH_STEP).round() * CompactMetrics::PLAYLIST_WIDTH_STEP;
    let h = (height / CompactMetrics::PLAYLIST_HEIGHT_STEP).round()
        * CompactMetrics::PLAYLIST_HEIGHT_STEP;
    (w.max(CompactMetrics::WIDTH), h.max(CompactMetrics::HEIGHT))
}

/// Frames for the three compact windows, in the caller's coordinate space.
#[derive(Clone, Debug)]
pub struct FrameSet {
    /// Main window.
    pub main: LogicalRect,
    /// Equalizer.
    pub equalizer: LogicalRect,
    /// Playlist.
    pub playlist: LogicalRect,
    /// Current dock links. Rebuilt after moves.
    pub links: Vec<DockLink>,
    /// Which windows are on screen.
    pub visible: [bool; 3],
}

impl FrameSet {
    /// A vertical tower. `origin` is the top-left of Main when `y_up` is false.
    pub fn tower(x: f64, y: f64, playlist_height: f64, y_up: bool) -> Self {
        let w = CompactMetrics::WIDTH;
        let h = CompactMetrics::HEIGHT;
        let ph = playlist_height.max(h);
        let (main, equalizer, playlist) = if y_up {
            (
                LogicalRect::new(x, y + h + ph, w, h),
                LogicalRect::new(x, y + ph, w, h),
                LogicalRect::new(x, y, w, ph),
            )
        } else {
            (
                LogicalRect::new(x, y, w, h),
                LogicalRect::new(x, y + h, w, h),
                LogicalRect::new(x, y + h + h, w, ph),
            )
        };
        let mut frames = Self {
            main,
            equalizer,
            playlist,
            links: Vec::new(),
            visible: [true, true, true],
        };
        frames.rebuild_links();
        frames
    }

    /// Rectangle for `id`.
    pub fn rect(&self, id: CompactWindowId) -> LogicalRect {
        match id {
            CompactWindowId::Main => self.main,
            CompactWindowId::Equalizer => self.equalizer,
            CompactWindowId::Playlist => self.playlist,
        }
    }

    fn set_rect(&mut self, id: CompactWindowId, rect: LogicalRect) {
        match id {
            CompactWindowId::Main => self.main = rect,
            CompactWindowId::Equalizer => self.equalizer = rect,
            CompactWindowId::Playlist => self.playlist = rect,
        }
    }

    fn is_visible(&self, id: CompactWindowId) -> bool {
        self.visible[id.index()]
    }

    /// Other visible windows.
    pub fn others(&self, id: CompactWindowId) -> Vec<LogicalRect> {
        CompactWindowId::ALL
            .into_iter()
            .filter(|other| *other != id && self.is_visible(*other))
            .map(|other| self.rect(other))
            .collect()
    }

    /// Rebuild links from current positions.
    pub fn rebuild_links(&mut self) {
        self.links.clear();
        let ids = CompactWindowId::ALL;
        for parent in ids {
            if !self.is_visible(parent) {
                continue;
            }
            for child in ids {
                if parent == child || !self.is_visible(child) {
                    continue;
                }
                if let Some(edge) =
                    dock_edge_if_snapped(self.rect(parent), self.rect(child), CompactMetrics::SNAP)
                {
                    self.links.push(DockLink {
                        parent,
                        child,
                        edge,
                    });
                }
            }
        }
    }

    /// Visual docked edges for a window. `y_up` matches the rect origin.
    pub fn edges_of(&self, id: CompactWindowId, y_up: bool) -> DockedEdges {
        if !self.is_visible(id) {
            return DockedEdges::NONE;
        }
        docked_edges(self.rect(id), &self.others(id), CompactMetrics::SNAP, y_up)
    }

    /// Move `id` by a logical delta, snap, and drag Main's docked children with it.
    pub fn move_window(
        &mut self,
        id: CompactWindowId,
        dx: f64,
        dy: f64,
        screen: Option<LogicalRect>,
    ) {
        let followers;
        if id == CompactWindowId::Main {
            followers = dock_followers(id, &self.links);
            for follower in &followers {
                if *follower == id {
                    continue;
                }
                let rect = self.rect(*follower).offset(dx, dy);
                self.set_rect(*follower, rect);
            }
        } else {
            followers = Vec::new();
        }
        let proposed = self.rect(id).offset(dx, dy);
        let followers_now = if id == CompactWindowId::Main {
            dock_followers(id, &self.links)
        } else {
            Vec::new()
        };
        let others: Vec<LogicalRect> = CompactWindowId::ALL
            .into_iter()
            .filter(|other| {
                *other != id && self.is_visible(*other) && !followers_now.contains(other)
            })
            .map(|other| self.rect(other))
            .collect();
        let snapped = snap_rect(proposed, &others, screen, CompactMetrics::SNAP);
        let sdx = snapped.x - proposed.x;
        let sdy = snapped.y - proposed.y;
        self.set_rect(id, snapped);
        if id == CompactWindowId::Main {
            for follower in followers {
                if follower == id {
                    continue;
                }
                let rect = self.rect(follower).offset(sdx, sdy);
                self.set_rect(follower, rect);
            }
        }
        self.rebuild_links();
    }

    /// Resize from the top-left (y-down) or bottom-left (y-up) and keep a tower flush.
    pub fn resize(&mut self, id: CompactWindowId, width: f64, height: f64, y_up: bool) {
        let old = self.rect(id);
        let dy = height - old.height;
        let mut next = old;
        next.width = width;
        next.height = height;
        if y_up {
            next.y -= dy;
        }
        self.set_rect(id, next);
        if dy.abs() < 0.01 {
            self.rebuild_links();
            return;
        }
        let mut moved = vec![id];
        for other in CompactWindowId::ALL {
            if other == id || !self.is_visible(other) {
                continue;
            }
            let rect = self.rect(other);
            let overlap_x = old.max_x().min(rect.max_x()) - old.min_x().max(rect.min_x());
            let attached = if y_up {
                (rect.max_y() - old.min_y()).abs() <= CompactMetrics::SNAP && overlap_x > 0.0
            } else {
                (rect.min_y() - old.max_y()).abs() <= CompactMetrics::SNAP && overlap_x > 0.0
            };
            if !attached {
                continue;
            }
            let group = dock_followers(other, &self.links);
            for follower in std::iter::once(other).chain(group) {
                if moved.contains(&follower) {
                    continue;
                }
                moved.push(follower);
                let mut rect = self.rect(follower);
                rect.y += if y_up { -dy } else { dy };
                self.set_rect(follower, rect);
            }
        }
        self.rebuild_links();
    }
}

impl CompactWindowId {
    fn index(self) -> usize {
        match self {
            CompactWindowId::Main => 0,
            CompactWindowId::Equalizer => 1,
            CompactWindowId::Playlist => 2,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snap_pulls_edges_within_threshold() {
        let moving = LogicalRect::new(108.0, 40.0, 275.0, 116.0);
        let other = LogicalRect::new(100.0, 200.0, 275.0, 116.0);
        let snapped = snap_rect(moving, &[other], None, 10.0);
        assert!((snapped.x - 100.0).abs() < 0.001);
        assert!((snapped.y - 40.0).abs() < 0.001);
    }

    #[test]
    fn snap_ignores_distant_windows() {
        let moving = LogicalRect::new(0.0, 0.0, 275.0, 116.0);
        let other = LogicalRect::new(400.0, 400.0, 275.0, 116.0);
        let snapped = snap_rect(moving, &[other], None, 10.0);
        assert_eq!(snapped.x, moving.x);
        assert_eq!(snapped.y, moving.y);
    }

    #[test]
    fn dock_below_and_followers_match_appkit_y_up() {
        let parent = LogicalRect::new(10.0, 200.0, 275.0, 116.0);
        let child = LogicalRect::new(12.0, 82.0, 275.0, 116.0);
        assert_eq!(
            dock_edge_if_snapped(parent, child, 10.0),
            Some(DockEdge::Top)
        );
        let links = [
            DockLink {
                parent: CompactWindowId::Main,
                child: CompactWindowId::Equalizer,
                edge: DockEdge::Top,
            },
            DockLink {
                parent: CompactWindowId::Equalizer,
                child: CompactWindowId::Playlist,
                edge: DockEdge::Top,
            },
        ];
        let followers = dock_followers(CompactWindowId::Main, &links);
        assert!(followers.contains(&CompactWindowId::Equalizer));
        assert!(followers.contains(&CompactWindowId::Playlist));
    }

    #[test]
    fn integer_scale_geometry() {
        let one = scaled_window_size(false, 275.0, 116.0, false, IntegerScale::One);
        assert_eq!(one, (275.0, 116.0));
        let two = scaled_window_size(false, 275.0, 116.0, false, IntegerScale::Two);
        assert_eq!(two, (550.0, 232.0));
        let shade = scaled_window_size(true, 275.0, 116.0, false, IntegerScale::Two);
        assert_eq!(shade.1, 28.0);
    }

    #[test]
    fn playlist_grid_holds_116_and_232() {
        assert_eq!(snap_playlist_size(275.0, 116.0), (275.0, 116.0));
        assert_eq!(snap_playlist_size(275.0, 232.0), (275.0, 232.0));
        assert_eq!(snap_playlist_size(280.0, 240.0), (275.0, 232.0));
        assert_eq!(snap_playlist_size(310.0, 140.0), (300.0, 145.0));
        assert_eq!(snap_playlist_size(100.0, 40.0), (275.0, 116.0));
    }

    #[test]
    fn dpi_picks_integer_scale() {
        assert_eq!(IntegerScale::from_dpi(96), IntegerScale::One);
        assert_eq!(IntegerScale::from_dpi(120), IntegerScale::One);
        assert_eq!(IntegerScale::from_dpi(144), IntegerScale::Two);
        assert_eq!(IntegerScale::from_dpi(192), IntegerScale::Two);
    }

    #[test]
    fn y_down_tower_collapses_to_single_seams() {
        let frames = FrameSet::tower(40.0, 10.0, 232.0, false);
        let main = frames.edges_of(CompactWindowId::Main, false);
        assert!(!main.top && main.bottom && !main.left && !main.right);
        let eq = frames.edges_of(CompactWindowId::Equalizer, false);
        assert!(eq.top && eq.bottom);
        let playlist = frames.edges_of(CompactWindowId::Playlist, false);
        assert!(playlist.top && !playlist.bottom);
        assert!((frames.equalizer.y - frames.main.max_y()).abs() < 0.001);
        assert!((frames.playlist.y - frames.equalizer.max_y()).abs() < 0.001);
    }

    #[test]
    fn dragging_main_moves_the_tower_and_snaps() {
        let mut frames = FrameSet::tower(40.0, 10.0, 232.0, false);
        let screen = LogicalRect::new(0.0, 0.0, 1200.0, 800.0);
        frames.move_window(CompactWindowId::Main, -36.0, 5.0, Some(screen));
        assert!(frames.main.x.abs() < 0.001, "snapped to the screen edge");
        assert!((frames.equalizer.x - frames.main.x).abs() < 0.001);
        assert!((frames.playlist.x - frames.main.x).abs() < 0.001);
        assert!((frames.equalizer.y - frames.main.max_y()).abs() < 0.001);
    }

    #[test]
    fn shade_pulls_docked_windows_up() {
        let mut frames = FrameSet::tower(0.0, 0.0, 232.0, false);
        frames.resize(CompactWindowId::Main, 275.0, 14.0, false);
        assert!((frames.main.height - 14.0).abs() < 0.001);
        assert!((frames.equalizer.y - 14.0).abs() < 0.001);
        assert!((frames.playlist.y - frames.equalizer.max_y()).abs() < 0.001);
    }

    #[test]
    fn docked_edges_ignore_distant_windows() {
        let main = LogicalRect::new(0.0, 200.0, 275.0, 116.0);
        let other = LogicalRect::new(400.0, 0.0, 275.0, 116.0);
        assert_eq!(docked_edges(main, &[other], 10.0, true), DockedEdges::NONE);
    }
}
