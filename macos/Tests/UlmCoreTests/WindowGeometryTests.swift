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

    func testOneAndHalfScaleSnapsToIntegerPointsAndDocks() {
        let main = scaledWindowSize(shaded: false, scale: .oneHalf)
        XCTAssertEqual(main.width, 413)
        XCTAssertEqual(main.height, 174)
        XCTAssertEqual(main.width.rounded(), main.width)
        XCTAssertEqual(main.height.rounded(), main.height)

        let eq = scaledWindowSize(shaded: false, scale: .oneHalf)
        let playlist = scaledWindowSize(
            shaded: false,
            playlistHeight: CompactMetrics.height,
            isPlaylist: true,
            scale: .oneHalf
        )
        XCTAssertEqual(eq.width, main.width)
        XCTAssertEqual(playlist.width, main.width)
        XCTAssertEqual(playlist.height, 174)

        let shade = scaledWindowSize(shaded: true, scale: .oneHalf)
        XCTAssertEqual(shade.height, 21)

        var scale = IntegerScale.one
        scale.toggle()
        XCTAssertEqual(scale, .oneAndQuarter)
        scale.toggle()
        XCTAssertEqual(scale, .oneHalf)
        scale.toggle()
        XCTAssertEqual(scale, .two)
        scale.toggle()
        XCTAssertEqual(scale, .one)

        let mainRect = LogicalRect(x: 40, y: 348, width: main.width, height: main.height)
        let eqRect = LogicalRect(x: 40, y: 174, width: eq.width, height: eq.height)
        let playlistRect = LogicalRect(x: 40, y: 0, width: playlist.width, height: playlist.height)
        XCTAssertEqual(dockEdgeIfSnapped(parent: mainRect, child: eqRect), .top)
        XCTAssertEqual(dockEdgeIfSnapped(parent: eqRect, child: playlistRect), .top)
        let edges = dockedEdges(of: eqRect, among: [mainRect, playlistRect])
        XCTAssertTrue(edges.top)
        XCTAssertTrue(edges.bottom)

        let scaled = restackVisibleTower(
            WindowLayout(
                frames: [
                    .main: LogicalRect(x: 40, y: 400, width: 413, height: 174),
                    .equalizer: LogicalRect(x: 40, y: 284, width: 413, height: 174),
                    .playlist: LogicalRect(x: 40, y: 0, width: 413, height: 174),
                ],
                visible: [.main: true, .equalizer: true, .playlist: true]
            )
        )
        XCTAssertEqual(scaled.frames[.equalizer]?.maxY ?? 0, 400, accuracy: 0.001)
        XCTAssertEqual(scaled.frames[.playlist]?.maxY ?? 0, scaled.frames[.equalizer]?.minY ?? -1, accuracy: 0.001)
    }

    func testLaunchScaleIsCompactRegardlessOfRetinaBacking() {
        XCTAssertEqual(IntegerScale.launchDefault, .one)
        let launch = scaledWindowSize(shaded: false, scale: IntegerScale.launchDefault)
        XCTAssertEqual(launch.width, CompactMetrics.width)
        XCTAssertEqual(launch.height, CompactMetrics.height)
        XCTAssertEqual(launch.width, 275)
        XCTAssertEqual(launch.height, 116)
    }

    func testOneAndQuarterScaleSnapsToIntegerPointsAndCycles() {
        let main = scaledWindowSize(shaded: false, scale: .oneAndQuarter)
        XCTAssertEqual(main.width, 344)
        XCTAssertEqual(main.height, 145)
        XCTAssertEqual(main.width.rounded(), main.width)
        XCTAssertEqual(main.height.rounded(), main.height)

        let shade = scaledWindowSize(shaded: true, scale: .oneAndQuarter)
        XCTAssertEqual(shade.height, 18)

        XCTAssertEqual(IntegerScale.from(factor: 1.25), .oneAndQuarter)
        XCTAssertEqual(IntegerScale.from(factor: 1.0), .one)
        XCTAssertEqual(IntegerScale.from(factor: 1.5), .oneHalf)
        XCTAssertEqual(IntegerScale.from(factor: 2.0), .two)
        XCTAssertEqual(IntegerScale.oneAndQuarter.label, "1.25×")
    }

    func testDefaultScalePickerUsesVisibleWidth() {
        XCTAssertEqual(IntegerScale.defaultForVisibleWidth(1280), .one)
        XCTAssertEqual(IntegerScale.defaultForVisibleWidth(1399), .one)
        XCTAssertEqual(IntegerScale.defaultForVisibleWidth(1400), .oneAndQuarter)
        XCTAssertEqual(IntegerScale.defaultForVisibleWidth(1680), .oneAndQuarter)
        XCTAssertEqual(IntegerScale.defaultForVisibleWidth(2000), .oneAndQuarter)
        XCTAssertEqual(IntegerScale.defaultForVisibleWidth(2001), .oneHalf)
        XCTAssertEqual(IntegerScale.defaultForVisibleWidth(2560), .oneHalf)

        let first = IntegerScale.resolveLaunchScale(storedFactor: nil, visibleWidth: 1512)
        XCTAssertEqual(first.scale, .oneAndQuarter)
        XCTAssertTrue(first.persist)

        let stored = IntegerScale.resolveLaunchScale(storedFactor: 2.0, visibleWidth: 1280)
        XCTAssertEqual(stored.scale, .two)
        XCTAssertFalse(stored.persist)
    }

    func testBackingSnapAlignsFractionalScaleToPixels() {
        XCTAssertTrue(scaleNeedsBackingSnap(1.25))
        XCTAssertTrue(scaleNeedsBackingSnap(1.5))
        XCTAssertFalse(scaleNeedsBackingSnap(1))
        XCTAssertFalse(scaleNeedsBackingSnap(2))

        XCTAssertEqual(alignedToBacking(0.625, backingScale: 1), 1, accuracy: 0.0001)
        XCTAssertEqual(alignedToBacking(0.625, backingScale: 2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(alignedToBacking(2.5, backingScale: 1), 3, accuracy: 0.0001)
        XCTAssertEqual(alignedToBacking(2.5, backingScale: 2), 2.5, accuracy: 0.0001)

        XCTAssertEqual(backingHairline(studio: true, windowScale: 1.25, backingScale: 1), 1, accuracy: 0.0001)
        XCTAssertEqual(backingHairline(studio: true, windowScale: 1.25, backingScale: 2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(backingHairline(studio: true, windowScale: 1, backingScale: 1), 0.5, accuracy: 0.0001)
    }

    func testPlaylistGrowSnapsToGrid() {
        XCTAssertEqual(snappedPlaylistHeight(116), 116)
        XCTAssertEqual(snappedPlaylistHeight(140), 141)
        XCTAssertEqual(snappedPlaylistHeight(150), 141)
    }

    func testDockedEdgesDetectVerticalTower() {
        // AppKit y-up: Main sits above EQ, EQ sits above Playlist.
        let main = LogicalRect(x: 40, y: 232, width: 275, height: 116)
        let eq = LogicalRect(x: 40, y: 116, width: 275, height: 116)
        let playlist = LogicalRect(x: 42, y: 0, width: 275, height: 116)

        let mainEdges = dockedEdges(of: main, among: [eq, playlist])
        XCTAssertFalse(mainEdges.top)
        XCTAssertTrue(mainEdges.bottom)
        XCTAssertFalse(mainEdges.left)
        XCTAssertFalse(mainEdges.right)

        let eqEdges = dockedEdges(of: eq, among: [main, playlist])
        XCTAssertTrue(eqEdges.top)
        XCTAssertTrue(eqEdges.bottom)

        let playlistEdges = dockedEdges(of: playlist, among: [main, eq])
        XCTAssertTrue(playlistEdges.top)
        XCTAssertFalse(playlistEdges.bottom)
    }

    func testDockedEdgesIgnoreDistantWindows() {
        let main = LogicalRect(x: 0, y: 200, width: 275, height: 116)
        let other = LogicalRect(x: 400, y: 0, width: 275, height: 116)
        XCTAssertEqual(dockedEdges(of: main, among: [other]), .none)
    }

    func testShadePullsDockedWindowsUp() {
        var layout = WindowLayout(
            frames: [
                .main: LogicalRect(x: 40, y: 334, width: 275, height: 14),
                .equalizer: LogicalRect(x: 40, y: 116, width: 275, height: 116),
                .playlist: LogicalRect(x: 40, y: 0, width: 275, height: 116),
            ],
            visible: [.main: true, .equalizer: true, .playlist: true]
        )
        let previous = LogicalRect(x: 40, y: 232, width: 275, height: 116)
        layout = restackAfterResize(layout, resized: .main, previous: previous)
        XCTAssertEqual(layout.frames[.equalizer]?.y ?? -1, 218, accuracy: 0.001)
        XCTAssertEqual(layout.frames[.playlist]?.y ?? -1, 102, accuracy: 0.001)
        XCTAssertEqual(
            (layout.frames[.equalizer]?.maxY ?? 0),
            layout.frames[.main]?.minY ?? -1,
            accuracy: 0.001
        )
    }

    func testHideEqualizerSnapsPlaylistToMain() {
        let layout = WindowLayout(
            frames: [
                .main: LogicalRect(x: 40, y: 232, width: 275, height: 116),
                .equalizer: LogicalRect(x: 40, y: 116, width: 275, height: 116),
                .playlist: LogicalRect(x: 40, y: 0, width: 275, height: 116),
            ],
            visible: [.main: true, .equalizer: true, .playlist: true]
        )
        let next = restackAfterHide(layout, hidden: .equalizer)
        XCTAssertEqual(next.visible[.equalizer], false)
        XCTAssertEqual(next.frames[.playlist]?.y ?? -1, 116, accuracy: 0.001)
        XCTAssertEqual(next.frames[.playlist]?.maxY ?? 0, 232, accuracy: 0.001)
    }

    func testShowEqualizerReopensTowerWithoutOverlap() {
        let layout = WindowLayout(
            frames: [
                .main: LogicalRect(x: 40, y: 232, width: 275, height: 116),
                .equalizer: LogicalRect(x: 40, y: 116, width: 275, height: 116),
                .playlist: LogicalRect(x: 40, y: 116, width: 275, height: 116),
            ],
            visible: [.main: true, .equalizer: false, .playlist: true]
        )
        let next = restackAfterShow(layout, shown: .equalizer)
        XCTAssertEqual(next.visible[.equalizer], true)
        XCTAssertEqual(next.frames[.equalizer]?.y ?? -1, 116, accuracy: 0.001)
        XCTAssertEqual(next.frames[.playlist]?.y ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(next.frames[.equalizer]?.maxY ?? 0, next.frames[.main]?.minY ?? -1, accuracy: 0.001)
        XCTAssertEqual(
            next.frames[.playlist]?.maxY ?? 0,
            next.frames[.equalizer]?.minY ?? -1,
            accuracy: 0.001
        )
    }

    func testHidePlaylistLeavesEqualizerDocked() {
        let layout = WindowLayout(
            frames: [
                .main: LogicalRect(x: 40, y: 232, width: 275, height: 116),
                .equalizer: LogicalRect(x: 40, y: 116, width: 275, height: 116),
                .playlist: LogicalRect(x: 40, y: 0, width: 275, height: 116),
            ],
            visible: [.main: true, .equalizer: true, .playlist: true]
        )
        let next = restackAfterHide(layout, hidden: .playlist)
        XCTAssertEqual(next.frames[.equalizer]?.y ?? -1, 116, accuracy: 0.001)
        XCTAssertEqual(next.visible[.playlist], false)
    }

    func testShadeEqualizerPullsPlaylistUp() {
        var layout = WindowLayout(
            frames: [
                .main: LogicalRect(x: 40, y: 232, width: 275, height: 116),
                .equalizer: LogicalRect(x: 40, y: 218, width: 275, height: 14),
                .playlist: LogicalRect(x: 40, y: 0, width: 275, height: 116),
            ],
            visible: [.main: true, .equalizer: true, .playlist: true]
        )
        let previous = LogicalRect(x: 40, y: 116, width: 275, height: 116)
        layout = restackAfterResize(layout, resized: .equalizer, previous: previous)
        XCTAssertEqual(layout.frames[.playlist]?.y ?? -1, 102, accuracy: 0.001)
        XCTAssertEqual(
            layout.frames[.playlist]?.maxY ?? 0,
            layout.frames[.equalizer]?.minY ?? -1,
            accuracy: 0.001
        )
    }
}
