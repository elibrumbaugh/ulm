import Foundation

/// Compact window identity used by snap and dock math.
public enum CompactWindowID: String, CaseIterable, Sendable {
    case main
    case equalizer
    case playlist
}

/// Axis-aligned rectangle in logical points, origin top-left for snap math
/// or AppKit bottom-left depending on the caller. Snap only cares about edges.
public struct LogicalRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func offsetBy(dx: Double, dy: Double) -> LogicalRect {
        LogicalRect(x: x + dx, y: y + dy, width: width, height: height)
    }
}

/// Compact window scale. Skins are authored at 1×.
public enum IntegerScale: Double, CaseIterable, Sendable {
    case one = 1
    case oneAndQuarter = 1.25
    case oneHalf = 1.5
    case two = 2

    public var factor: Double { rawValue }

    public var label: String {
        switch self {
        case .one: return "1×"
        case .oneAndQuarter: return "1.25×"
        case .oneHalf: return "1.5×"
        case .two: return "2×"
        }
    }

    /// Compact launch zoom when the display width is unknown. AppKit already
    /// rasterizes 1× point sizes at the display backing scale, so Retina must
    /// not default the window to 2×.
    public static let launchDefault: IntegerScale = .one

    /// First-launch scale from the main screen's visible width in points.
    /// Under 1400 pt → 1×, 1400…2000 pt → 1.25×, over 2000 pt → 1.5×.
    public static func defaultForVisibleWidth(_ width: Double) -> IntegerScale {
        if width < 1400 { return .one }
        if width <= 2000 { return .oneAndQuarter }
        return .oneHalf
    }

    /// Resolve a stored preference, or pick and mark a first-launch default.
    public static func resolveLaunchScale(
        storedFactor: Double?,
        visibleWidth: Double
    ) -> (scale: IntegerScale, persist: Bool) {
        if let storedFactor {
            return (from(factor: storedFactor), false)
        }
        return (defaultForVisibleWidth(visibleWidth), true)
    }

    public mutating func toggle() {
        switch self {
        case .one: self = .oneAndQuarter
        case .oneAndQuarter: self = .oneHalf
        case .oneHalf: self = .two
        case .two: self = .one
        }
    }

    public static func from(factor: Double) -> IntegerScale {
        allCases.min(by: { abs($0.factor - factor) < abs($1.factor - factor) }) ?? .one
    }
}

/// Round `value` onto the backing-pixel grid (`1 / backingScale` points).
public func alignedToBacking(_ value: Double, backingScale: Double) -> Double {
    let backing = max(backingScale, 1)
    return (value * backing).rounded() / backing
}

/// Studio hairline width in points, snapped to whole backing pixels.
public func backingHairline(studio: Bool, windowScale: Double, backingScale: Double) -> Double {
    if !studio { return 1 }
    let desired = max(0.5, 0.5 * windowScale)
    if !scaleNeedsBackingSnap(windowScale) {
        return desired
    }
    let backing = max(backingScale, 1)
    let pixel = 1 / backing
    return max(pixel, alignedToBacking(desired, backingScale: backing))
}

/// True when window zoom is not an integer and drawing must snap to backing pixels.
public func scaleNeedsBackingSnap(_ windowScale: Double) -> Bool {
    abs(windowScale - windowScale.rounded()) > 0.001
}

/// Snap a scaled length to a whole point so window frames stay on the pixel grid.
public func snappedPoint(_ value: Double) -> Double {
    value.rounded()
}

/// Shared compact metrics at 1×.
public enum CompactMetrics {
    public static let width: Double = 275
    public static let height: Double = 116
    public static let shadeHeight: Double = 14
    public static let titleHeight: Double = 14
    public static let snapThreshold: Double = 10
    public static let playlistRow: Double = 13
    public static let playlistGrowStep: Double = 25
}

/// Size of a compact window after shade and integer scale.
public func scaledWindowSize(
    shaded: Bool,
    playlistHeight: Double = CompactMetrics.height,
    isPlaylist: Bool = false,
    scale: IntegerScale
) -> (width: Double, height: Double) {
    let logicalHeight: Double
    if shaded {
        logicalHeight = CompactMetrics.shadeHeight
    } else if isPlaylist {
        logicalHeight = max(CompactMetrics.height, playlistHeight)
    } else {
        logicalHeight = CompactMetrics.height
    }
    return (
        snappedPoint(CompactMetrics.width * scale.factor),
        snappedPoint(logicalHeight * scale.factor)
    )
}

/// Snap `moving` to `others` and optional `screen` edges within `threshold`.
public func snapRect(
    _ moving: LogicalRect,
    to others: [LogicalRect],
    screen: LogicalRect?,
    threshold: Double = CompactMetrics.snapThreshold
) -> LogicalRect {
    var result = moving
    var bestDX = threshold + 1
    var bestDY = threshold + 1
    var snappedX = result.x
    var snappedY = result.y

    func considerX(_ candidate: Double, delta: Double) {
        let mag = abs(delta)
        if mag <= threshold && mag < bestDX {
            bestDX = mag
            snappedX = candidate
        }
    }
    func considerY(_ candidate: Double, delta: Double) {
        let mag = abs(delta)
        if mag <= threshold && mag < bestDY {
            bestDY = mag
            snappedY = candidate
        }
    }

    var targets = others
    if let screen {
        targets.append(screen)
    }

    for other in targets {
        considerX(other.minX, delta: moving.minX - other.minX)
        considerX(other.maxX - moving.width, delta: moving.maxX - other.maxX)
        considerX(other.maxX, delta: moving.minX - other.maxX)
        considerX(other.minX - moving.width, delta: moving.maxX - other.minX)

        considerY(other.minY, delta: moving.minY - other.minY)
        considerY(other.maxY - moving.height, delta: moving.maxY - other.maxY)
        considerY(other.maxY, delta: moving.minY - other.maxY)
        considerY(other.minY - moving.height, delta: moving.maxY - other.minY)
    }

    if bestDX <= threshold {
        result.x = snappedX
    }
    if bestDY <= threshold {
        result.y = snappedY
    }
    return result
}

/// Edges that can dock two compact windows.
public enum DockEdge: String, Sendable {
    case left
    case right
    case top
    case bottom
}

/// A dock link: `child` sits on `edge` of `parent`.
public struct DockLink: Equatable, Sendable {
    public var parent: CompactWindowID
    public var child: CompactWindowID
    public var edge: DockEdge

    public init(parent: CompactWindowID, child: CompactWindowID, edge: DockEdge) {
        self.parent = parent
        self.child = child
        self.edge = edge
    }
}

/// If two rects share an edge within `threshold`, return the child's dock edge
/// relative to the parent.
public func dockEdgeIfSnapped(
    parent: LogicalRect,
    child: LogicalRect,
    threshold: Double = CompactMetrics.snapThreshold
) -> DockEdge? {
    let overlapX = min(parent.maxX, child.maxX) - max(parent.minX, child.minX)
    let overlapY = min(parent.maxY, child.maxY) - max(parent.minY, child.minY)
    if abs(child.minX - parent.maxX) <= threshold && overlapY > 0 {
        return .right
    }
    if abs(child.maxX - parent.minX) <= threshold && overlapY > 0 {
        return .left
    }
    if abs(child.minY - parent.maxY) <= threshold && overlapX > 0 {
        return .bottom
    }
    if abs(child.maxY - parent.minY) <= threshold && overlapX > 0 {
        return .top
    }
    return nil
}

/// Place `child` flush against `parent` on `edge`, keeping the child's size.
public func dockedRect(parent: LogicalRect, child: LogicalRect, edge: DockEdge) -> LogicalRect {
    switch edge {
    case .right:
        return LogicalRect(x: parent.maxX, y: child.y, width: child.width, height: child.height)
    case .left:
        return LogicalRect(
            x: parent.minX - child.width,
            y: child.y,
            width: child.width,
            height: child.height
        )
    case .bottom:
        return LogicalRect(x: child.x, y: parent.maxY, width: child.width, height: child.height)
    case .top:
        return LogicalRect(
            x: child.x,
            y: parent.minY - child.height,
            width: child.width,
            height: child.height
        )
    }
}

/// Visual edges of a compact window that sit flush against another window.
public struct DockedEdges: Equatable, Sendable {
    public var top: Bool
    public var bottom: Bool
    public var left: Bool
    public var right: Bool

    public static let none = DockedEdges()

    public init(top: Bool = false, bottom: Bool = false, left: Bool = false, right: Bool = false) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
    }

    public var isEmpty: Bool { !top && !bottom && !left && !right }
}

/// Detect which visual edges of `rect` sit flush against `others`.
///
/// `yUp` is true for AppKit window frames (origin bottom-left). Snap uses the
/// same 10 pt threshold as `dockEdgeIfSnapped`.
public func dockedEdges(
    of rect: LogicalRect,
    among others: [LogicalRect],
    threshold: Double = CompactMetrics.snapThreshold,
    yUp: Bool = true
) -> DockedEdges {
    var edges = DockedEdges()
    for other in others {
        let overlapX = min(rect.maxX, other.maxX) - max(rect.minX, other.minX)
        let overlapY = min(rect.maxY, other.maxY) - max(rect.minY, other.minY)
        if overlapY > 0 {
            if abs(rect.minX - other.maxX) <= threshold {
                edges.left = true
            }
            if abs(rect.maxX - other.minX) <= threshold {
                edges.right = true
            }
        }
        if overlapX > 0 {
            let minTouchesOtherMax = abs(rect.minY - other.maxY) <= threshold
            let maxTouchesOtherMin = abs(rect.maxY - other.minY) <= threshold
            if yUp {
                if minTouchesOtherMax { edges.bottom = true }
                if maxTouchesOtherMin { edges.top = true }
            } else {
                if minTouchesOtherMax { edges.top = true }
                if maxTouchesOtherMin { edges.bottom = true }
            }
        }
    }
    return edges
}

/// Windows that should follow `leader` through the dock graph.
public func dockFollowers(
    of leader: CompactWindowID,
    links: [DockLink]
) -> [CompactWindowID] {
    var seen: Set<CompactWindowID> = [leader]
    var queue: [CompactWindowID] = [leader]
    var followers: [CompactWindowID] = []
    while let current = queue.first {
        queue.removeFirst()
        for link in links where link.parent == current || link.child == current {
            let other = link.parent == current ? link.child : link.parent
            if seen.insert(other).inserted {
                followers.append(other)
                queue.append(other)
            }
        }
    }
    return followers
}

/// Snap playlist height to the 25 pt grow grid, never below 116.
public func snappedPlaylistHeight(_ height: Double) -> Double {
    let minH = CompactMetrics.height
    if height <= minH {
        return minH
    }
    let extra = height - minH
    let steps = (extra / CompactMetrics.playlistGrowStep).rounded()
    return minH + steps * CompactMetrics.playlistGrowStep
}

/// Visible compact-window frames used by restack math.
public struct WindowLayout: Equatable, Sendable {
    public var frames: [CompactWindowID: LogicalRect]
    public var visible: [CompactWindowID: Bool]

    public init(
        frames: [CompactWindowID: LogicalRect],
        visible: [CompactWindowID: Bool]
    ) {
        self.frames = frames
        self.visible = visible
    }

    public func isVisible(_ id: CompactWindowID) -> Bool {
        visible[id] ?? false
    }

    public func rect(_ id: CompactWindowID) -> LogicalRect? {
        frames[id]
    }
}

/// After a window changes height, keep windows docked on the moving edge flush.
///
/// `yUp` is true for AppKit frames. Shade keeps the visual top edge fixed, so a
/// shorter Main window pulls EQ and Playlist up with it.
public func restackAfterResize(
    _ layout: WindowLayout,
    resized: CompactWindowID,
    previous: LogicalRect,
    yUp: Bool = true,
    threshold: Double = CompactMetrics.snapThreshold
) -> WindowLayout {
    var next = layout
    guard let current = next.frames[resized] else { return next }
    let dy = current.height - previous.height
    if abs(dy) < 0.01 {
        return next
    }

    var moved: Set<CompactWindowID> = [resized]
    let links = dockLinks(in: next, threshold: threshold)
    for other in CompactWindowID.allCases {
        guard other != resized, next.isVisible(other), let rect = next.frames[other] else {
            continue
        }
        let overlapX = min(previous.maxX, rect.maxX) - max(previous.minX, rect.minX)
        let attachedBelow: Bool
        if yUp {
            attachedBelow = abs(rect.maxY - previous.minY) <= threshold && overlapX > 0
        } else {
            attachedBelow = abs(rect.minY - previous.maxY) <= threshold && overlapX > 0
        }
        guard attachedBelow else { continue }
        let group = [other] + dockFollowers(of: other, links: links)
        for follower in group where !moved.contains(follower) {
            guard var followerRect = next.frames[follower] else { continue }
            followerRect.y += yUp ? -dy : dy
            next.frames[follower] = followerRect
            moved.insert(follower)
        }
    }
    return next
}

/// Close the gap left by hiding a docked window, then pull the chain below it up.
public func restackAfterHide(
    _ layout: WindowLayout,
    hidden: CompactWindowID,
    yUp: Bool = true,
    threshold: Double = CompactMetrics.snapThreshold
) -> WindowLayout {
    var next = layout
    next.visible[hidden] = false
    guard let gone = layout.frames[hidden] else { return next }

    let remaining = CompactWindowID.allCases.filter { $0 != hidden && next.isVisible($0) }
    var above: CompactWindowID?
    var below: [CompactWindowID] = []
    for id in remaining {
        guard let rect = next.frames[id] else { continue }
        let overlapX = min(gone.maxX, rect.maxX) - max(gone.minX, rect.minX)
        guard overlapX > 0 else { continue }
        if yUp {
            if abs(rect.minY - gone.maxY) <= threshold {
                above = id
            }
            if abs(rect.maxY - gone.minY) <= threshold {
                below.append(id)
            }
        } else {
            if abs(rect.maxY - gone.minY) <= threshold {
                above = id
            }
            if abs(rect.minY - gone.maxY) <= threshold {
                below.append(id)
            }
        }
    }

    guard !below.isEmpty else { return next }
    let links = dockLinks(in: layout, threshold: threshold)
    var chain: [CompactWindowID] = []
    var seen: Set<CompactWindowID> = [hidden]
    if let above {
        seen.insert(above)
    }
    for start in below {
        for id in [start] + dockFollowers(of: start, links: links) where seen.insert(id).inserted {
            guard let rect = layout.frames[id] else { continue }
            let sitsBelow = yUp
                ? rect.maxY <= gone.minY + threshold
                : rect.minY + threshold >= gone.maxY
            if sitsBelow {
                chain.append(id)
            }
        }
    }

    if let above, let anchor = next.frames[above] {
        var cursor = anchor
        for id in chain.sorted(by: { lhs, rhs in
            let ly = next.frames[lhs]?.minY ?? 0
            let ry = next.frames[rhs]?.minY ?? 0
            return yUp ? ly > ry : ly < ry
        }) {
            guard var rect = next.frames[id] else { continue }
            if yUp {
                rect.y = cursor.minY - rect.height
                rect.x = cursor.x
            } else {
                rect.y = cursor.maxY
                rect.x = cursor.x
            }
            next.frames[id] = rect
            cursor = rect
        }
    } else {
        let shift = gone.height
        for id in chain {
            guard var rect = next.frames[id] else { continue }
            rect.y += yUp ? shift : -shift
            next.frames[id] = rect
        }
    }
    return next
}

/// Re-insert a shown window into a vertical tower when neighbours are still docked.
public func restackAfterShow(
    _ layout: WindowLayout,
    shown: CompactWindowID,
    yUp: Bool = true,
    threshold: Double = CompactMetrics.snapThreshold
) -> WindowLayout {
    var next = layout
    next.visible[shown] = true
    guard shown != .main, next.isVisible(.main), let main = next.frames[.main],
          var placed = next.frames[shown]
    else {
        return next
    }

    let aligned = abs(main.x - placed.x) <= threshold
        || (min(main.maxX, placed.maxX) - max(main.minX, placed.minX)) > 0
    guard aligned else { return next }

    var parentRect = main
    if shown == .playlist, next.isVisible(.equalizer), let eq = next.frames[.equalizer],
       abs(eq.x - main.x) <= threshold
    {
        parentRect = eq
    }

    placed.x = parentRect.x
    if yUp {
        placed.y = parentRect.minY - placed.height
    } else {
        placed.y = parentRect.maxY
    }
    next.frames[shown] = placed

    if shown == .equalizer, next.isVisible(.playlist), var playlist = next.frames[.playlist] {
        let playlistAligned = abs(playlist.x - main.x) <= threshold
            || (min(main.maxX, playlist.maxX) - max(main.minX, playlist.minX)) > 0
        if playlistAligned {
            playlist.x = placed.x
            if yUp {
                playlist.y = placed.minY - playlist.height
            } else {
                playlist.y = placed.maxY
            }
            next.frames[.playlist] = playlist
        }
    }
    return next
}

/// Keep a vertical Main / EQ / Playlist tower flush after scale or shade.
public func restackVisibleTower(
    _ layout: WindowLayout,
    yUp: Bool = true,
    threshold: Double = CompactMetrics.snapThreshold
) -> WindowLayout {
    var next = layout
    guard next.isVisible(.main), let main = next.frames[.main] else { return next }

    func aligned(_ rect: LogicalRect, with other: LogicalRect) -> Bool {
        abs(rect.x - other.x) <= threshold
            || (min(rect.maxX, other.maxX) - max(rect.minX, other.minX)) > 0
    }

    var anchor = main
    if next.isVisible(.equalizer), var eq = next.frames[.equalizer], aligned(eq, with: main) {
        eq.x = main.x
        if yUp {
            eq.y = main.minY - eq.height
        } else {
            eq.y = main.maxY
        }
        next.frames[.equalizer] = eq
        anchor = eq
    }
    if next.isVisible(.playlist), var playlist = next.frames[.playlist], aligned(playlist, with: anchor) {
        playlist.x = anchor.x
        if yUp {
            playlist.y = anchor.minY - playlist.height
        } else {
            playlist.y = anchor.maxY
        }
        next.frames[.playlist] = playlist
    }
    return next
}

func dockLinks(in layout: WindowLayout, threshold: Double) -> [DockLink] {
    var links: [DockLink] = []
    let ids = CompactWindowID.allCases
    for i in 0..<ids.count {
        for j in 0..<ids.count where i != j {
            guard
                layout.isVisible(ids[i]),
                layout.isVisible(ids[j]),
                let parent = layout.frames[ids[i]],
                let child = layout.frames[ids[j]]
            else { continue }
            if let edge = dockEdgeIfSnapped(parent: parent, child: child, threshold: threshold) {
                links.append(DockLink(parent: ids[i], child: ids[j], edge: edge))
            }
        }
    }
    return links
}
