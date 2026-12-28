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

/// Integer window scale. Skins are authored at 1×.
public enum IntegerScale: Int, CaseIterable, Sendable {
    case one = 1
    case two = 2

    public var factor: Double { Double(rawValue) }

    /// Compact launch zoom. AppKit already rasterizes 1× point sizes at the
    /// display backing scale, so Retina must not default the window to 2×.
    public static let launchDefault: IntegerScale = .one

    public mutating func toggle() {
        self = self == .one ? .two : .one
    }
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
    return (CompactMetrics.width * scale.factor, logicalHeight * scale.factor)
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
