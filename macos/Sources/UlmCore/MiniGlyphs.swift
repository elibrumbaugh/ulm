import Foundation

/// Mini transport glyphs. One metrics table drives drawing and the centroid test.
public enum MiniGlyphKind: String, Equatable, Sendable, CaseIterable {
    case previous
    case play
    case pause
    case next
    case expand
}

public struct MiniGlyphMetrics: Equatable, Sendable {
    public var barWidth: Double
    public var barHeight: Double
    public var triangleWidth: Double
    public var triangleHeight: Double
    public var skipGap: Double
    public var pauseGap: Double
    public var playShiftFraction: Double
    public var expandInsetFraction: Double
    public var expandStroke: Double

    public static let standard = MiniGlyphMetrics(
        barWidth: 1.5,
        barHeight: 7,
        triangleWidth: 6,
        triangleHeight: 7,
        skipGap: 1.5,
        pauseGap: 3,
        playShiftFraction: 0.09,
        expandInsetFraction: 0.28,
        expandStroke: 1.25
    )

    public var playShift: Double { triangleWidth * playShiftFraction }
}

public struct MiniGlyphBar: Equatable, Sendable {
    public var rect: LogicalRect
}

public struct MiniGlyphTriangle: Equatable, Sendable {
    public var tipX: Double
    public var baseX: Double
    public var midY: Double
    public var halfHeight: Double
}

public struct MiniGlyphLayout: Equatable, Sendable {
    public var bars: [LogicalRect]
    public var triangle: MiniGlyphTriangle?
    public var expand: LogicalRect?
    public var centroidX: Double
    public var centroidY: Double
}

/// Lay out one glyph in a key and snap every edge to the backing-pixel grid.
public func miniGlyphLayout(
    kind: MiniGlyphKind,
    key: LogicalRect,
    backingScale: Double,
    metrics: MiniGlyphMetrics = .standard
) -> MiniGlyphLayout {
    let cx = key.x + key.width / 2
    let cy = key.y + key.height / 2
    let scale = max(backingScale, 1)
    func snap(_ value: Double) -> Double { alignedToBacking(value, backingScale: scale) }

    switch kind {
    case .pause:
        let gap = metrics.pauseGap
        let width = metrics.barWidth
        let height = metrics.barHeight
        let left = LogicalRect(
            x: snap(cx - gap / 2 - width),
            y: snap(cy - height / 2),
            width: snap(width),
            height: snap(height)
        )
        let right = LogicalRect(
            x: snap(cx + gap / 2),
            y: snap(cy - height / 2),
            width: snap(width),
            height: snap(height)
        )
        return finished(bars: [left, right], triangle: nil, expand: nil)
    case .play:
        let width = snap(metrics.triangleWidth)
        let height = metrics.triangleHeight
        // Snap the triangle as one piece so the 9% optical shift survives the pixel grid.
        let baseX = snap(cx - width / 2 + metrics.playShift)
        let triangle = MiniGlyphTriangle(
            tipX: baseX + width,
            baseX: baseX,
            midY: snap(cy),
            halfHeight: height / 2
        )
        return finished(bars: [], triangle: triangle, expand: nil)
    case .previous, .next:
        let pointingRight = kind == .next
        let group = skipGroup(pointingRight: pointingRight, cx: cx, cy: cy, metrics: metrics)
        let dx = cx - group.centroidX
        let shiftedBars = group.bars.map {
            LogicalRect(x: snap($0.x + dx), y: snap($0.y), width: snap($0.width), height: snap($0.height))
        }
        let shiftedTriangle = group.triangle.map {
            MiniGlyphTriangle(
                tipX: snap($0.tipX + dx),
                baseX: snap($0.baseX + dx),
                midY: snap($0.midY),
                halfHeight: $0.halfHeight
            )
        }
        return finished(bars: shiftedBars, triangle: shiftedTriangle, expand: nil)
    case .expand:
        let inset = max(5, key.width * metrics.expandInsetFraction)
        let box = LogicalRect(
            x: snap(key.x + inset),
            y: snap(key.y + inset),
            width: snap(key.width - inset * 2),
            height: snap(key.height - inset * 2)
        )
        return finished(bars: [], triangle: nil, expand: box)
    }
}

/// Expected play centroid after the classic rightward optical shift.
public func miniPlayCentroidTarget(key: LogicalRect, metrics: MiniGlyphMetrics = .standard) -> (x: Double, y: Double) {
    let layout = miniGlyphLayout(kind: .play, key: key, backingScale: 1, metrics: metrics)
    return (layout.centroidX, layout.centroidY)
}

private func skipGroup(
    pointingRight: Bool,
    cx: Double,
    cy: Double,
    metrics: MiniGlyphMetrics
) -> MiniGlyphLayout {
    let width = metrics.triangleWidth
    let height = metrics.triangleHeight
    let bar = LogicalRect(
        x: pointingRight ? cx + width / 2 + metrics.skipGap : cx - width / 2 - metrics.skipGap - metrics.barWidth,
        y: cy - metrics.barHeight / 2,
        width: metrics.barWidth,
        height: metrics.barHeight
    )
    let triangle: MiniGlyphTriangle
    if pointingRight {
        let baseX = cx - width / 2 - metrics.skipGap
        triangle = MiniGlyphTriangle(tipX: baseX + width, baseX: baseX, midY: cy, halfHeight: height / 2)
    } else {
        let baseX = cx + width / 2 + metrics.skipGap
        triangle = MiniGlyphTriangle(tipX: baseX - width, baseX: baseX, midY: cy, halfHeight: height / 2)
    }
    return finished(bars: [bar], triangle: triangle, expand: nil)
}

private func finished(
    bars: [LogicalRect],
    triangle: MiniGlyphTriangle?,
    expand: LogicalRect?
) -> MiniGlyphLayout {
    var mass = 0.0
    var momentX = 0.0
    var momentY = 0.0
    for bar in bars {
        let area = bar.width * bar.height
        mass += area
        momentX += area * (bar.x + bar.width / 2)
        momentY += area * (bar.y + bar.height / 2)
    }
    if let triangle {
        let width = abs(triangle.tipX - triangle.baseX)
        let area = width * triangle.halfHeight
        // Triangle centroid sits one third of the way from the base toward the tip.
        let centroidX = triangle.baseX + (triangle.tipX - triangle.baseX) / 3
        mass += area
        momentX += area * centroidX
        momentY += area * triangle.midY
    }
    if let expand {
        // Square outline: equal stroke on every side, so the centroid is the box center.
        mass += 1
        momentX += expand.x + expand.width / 2
        momentY += expand.y + expand.height / 2
    }
    let centroidX = mass > 0 ? momentX / mass : 0
    let centroidY = mass > 0 ? momentY / mass : 0
    return MiniGlyphLayout(
        bars: bars,
        triangle: triangle,
        expand: expand,
        centroidX: centroidX,
        centroidY: centroidY
    )
}
