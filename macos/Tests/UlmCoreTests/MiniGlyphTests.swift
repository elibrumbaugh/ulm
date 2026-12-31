import XCTest
@testable import UlmCore

final class MiniGlyphTests: XCTestCase {
    let key = LogicalRect(x: 10, y: 20, width: 32, height: 22)

    func testSkipPauseAndExpandCentroidsSitOnTheKeyCenter() {
        let cx = key.x + key.width / 2
        let cy = key.y + key.height / 2
        for scale in [1.0, 1.25, 1.5, 2.0] {
            for kind in [MiniGlyphKind.previous, .pause, .next, .expand] {
                let layout = miniGlyphLayout(kind: kind, key: key, backingScale: scale)
                XCTAssertEqual(layout.centroidX, cx, accuracy: 0.5 / scale + 0.35, "\(kind) x at \(scale)×")
                XCTAssertEqual(layout.centroidY, cy, accuracy: 0.5 / scale + 0.35, "\(kind) y at \(scale)×")
            }
        }
    }

    func testPlayGlyphKeepsItsOpticalShift() {
        let layout = miniGlyphLayout(kind: .play, key: key, backingScale: 2)
        let target = miniPlayCentroidTarget(key: key)
        XCTAssertEqual(layout.centroidX, target.x, accuracy: 0.5)
        guard let triangle = layout.triangle else {
            return XCTFail("play glyph needs a triangle")
        }
        let boxCenter = (triangle.baseX + triangle.tipX) / 2
        // A 9% shift moves the bounding box right of the key; the mass centroid stays left of centre.
        XCTAssertGreaterThan(boxCenter, key.x + key.width / 2)
        let unshiftedMass = key.x + key.width / 2 - MiniGlyphMetrics.standard.triangleWidth / 6
        XCTAssertGreaterThan(layout.centroidX, unshiftedMass)
        let shift = MiniGlyphMetrics.standard.playShift
        XCTAssertEqual(shift, MiniGlyphMetrics.standard.triangleWidth * 0.09, accuracy: 0.001)
    }

    func testGlyphEdgesSnapToBackingPixels() {
        for scale in [1.0, 1.25, 1.5, 2.0] {
            let layout = miniGlyphLayout(kind: .pause, key: key, backingScale: scale)
            for bar in layout.bars {
                XCTAssertEqual(bar.x * scale, (bar.x * scale).rounded(), accuracy: 0.001)
                XCTAssertEqual(bar.y * scale, (bar.y * scale).rounded(), accuracy: 0.001)
            }
        }
    }
}
