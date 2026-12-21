import XCTest
@testable import UlmCore

final class WindowGeometryTests: XCTestCase {
    func testSnapPullsEdgesWithinThreshold() {
        let moving = LogicalRect(x: 108, y: 40, width: 275, height: 116)
        let other = LogicalRect(x: 100, y: 200, width: 275, height: 116)
        let snapped = snapRect(moving, to: [other], screen: nil, threshold: 10)
        XCTAssertEqual(snapped.x, 100, accuracy: 0.001)
        XCTAssertEqual(snapped.y, 40, accuracy: 0.001)
    }

    func testSnapIgnoresDistantWindows() {
        let moving = LogicalRect(x: 0, y: 0, width: 275, height: 116)
        let other = LogicalRect(x: 400, y: 400, width: 275, height: 116)
        let snapped = snapRect(moving, to: [other], screen: nil, threshold: 10)
        XCTAssertEqual(snapped, moving)
    }

    func testDockBelowAndFollowers() {
        let parent = LogicalRect(x: 10, y: 200, width: 275, height: 116)
        let child = LogicalRect(x: 12, y: 82, width: 275, height: 116)
        XCTAssertEqual(dockEdgeIfSnapped(parent: parent, child: child), .top)

        let links = [
            DockLink(parent: .main, child: .equalizer, edge: .top),
            DockLink(parent: .equalizer, child: .playlist, edge: .top),
        ]
        XCTAssertEqual(Set(dockFollowers(of: .main, links: links)), Set([.equalizer, .playlist]))
    }

    func testIntegerScaleGeometry() {
        let one = scaledWindowSize(shaded: false, scale: .one)
        XCTAssertEqual(one.width, 275)
        XCTAssertEqual(one.height, 116)
        let two = scaledWindowSize(shaded: false, scale: .two)
        XCTAssertEqual(two.width, 550)
        XCTAssertEqual(two.height, 232)
        let shade = scaledWindowSize(shaded: true, scale: .two)
        XCTAssertEqual(shade.height, 28)
    }

    func testPlaylistGrowSnapsToGrid() {
        XCTAssertEqual(snappedPlaylistHeight(116), 116)
        XCTAssertEqual(snappedPlaylistHeight(140), 141)
        XCTAssertEqual(snappedPlaylistHeight(150), 141)
    }
}
