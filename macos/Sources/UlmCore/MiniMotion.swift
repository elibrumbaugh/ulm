import Foundation

/// Window corner kept fixed while a Mini frame morphs.
public enum MiniAnchorCorner: String, Equatable, Sendable {
    case bottomLeft
    case bottomRight
    case topLeft
    case topRight
}

/// Pick the corner nearest the screen edges the window sits against.
/// Rectangles use AppKit coordinates: origin at the bottom-left.
public func miniAnchorCorner(window: LogicalRect, screen: LogicalRect) -> MiniAnchorCorner {
    let leftGap = window.minX - screen.minX
    let rightGap = screen.maxX - window.maxX
    let bottomGap = window.minY - screen.minY
    let topGap = screen.maxY - window.maxY
    let anchorRight = rightGap < leftGap
    let anchorTop = topGap < bottomGap
    switch (anchorTop, anchorRight) {
    case (true, true): return .topRight
    case (true, false): return .topLeft
    case (false, true): return .bottomRight
    case (false, false): return .bottomLeft
    }
}

/// Resize `window` to `size` while keeping `corner` fixed. Never recenters.
public func miniFrameAnchored(
    window: LogicalRect,
    size: (width: Double, height: Double),
    corner: MiniAnchorCorner
) -> LogicalRect {
    var next = LogicalRect(x: window.x, y: window.y, width: size.width, height: size.height)
    switch corner {
    case .bottomLeft:
        break
    case .bottomRight:
        next.x = window.maxX - size.width
    case .topLeft:
        next.y = window.maxY - size.height
    case .topRight:
        next.x = window.maxX - size.width
        next.y = window.maxY - size.height
    }
    return next
}

/// Interruptible morph target. A new request retargets from the live frame.
public struct MiniMotionRetarget: Equatable, Sendable {
    public private(set) var generation: Int = 0
    public private(set) var current: LogicalRect
    public private(set) var target: LogicalRect
    public private(set) var running: Bool = false

    public init(frame: LogicalRect) {
        current = frame
        target = frame
    }

    /// Start or retarget. Returns the generation the caller must present.
    @discardableResult
    public mutating func retarget(from live: LogicalRect, to next: LogicalRect) -> Int {
        generation += 1
        current = live
        target = next
        running = live != next
        return generation
    }

    /// Advance the live frame. Ignores stale generations.
    public mutating func present(_ frame: LogicalRect, generation: Int) {
        guard generation == self.generation else { return }
        current = frame
        if frame == target {
            running = false
        }
    }

    public func isCurrent(_ generation: Int) -> Bool {
        generation == self.generation
    }
}
