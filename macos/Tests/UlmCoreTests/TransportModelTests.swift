import XCTest
@testable import UlmCore

final class TransportModelTests: XCTestCase {
    func testPlaylistReplacePlayAndRemove() {
        var model = TransportModel()
        model.replace(with: [
            PlaylistRow(title: "Study No. 4", path: "/tmp/a.wav", durationSecs: 12),
            PlaylistRow(title: "Grid", path: "/tmp/b.wav", durationSecs: 8),
        ])
        XCTAssertEqual(model.currentIndex, 0)
        model.play()
        XCTAssertEqual(model.state, .playing)
        model.next()
        XCTAssertEqual(model.currentIndex, 1)
        model.selectedIndex = 1
        model.removeSelected()
        XCTAssertEqual(model.rows.count, 1)
        XCTAssertEqual(model.currentIndex, 0)
        model.clear()
        XCTAssertTrue(model.isEmpty)
        XCTAssertEqual(model.state, .stopped)
    }

    func testTransportKeysAndRepeatCycle() {
        var model = TransportModel(rows: [
            PlaylistRow(title: "A", path: "a"),
            PlaylistRow(title: "B", path: "b"),
        ], currentIndex: 0, selectedIndex: 0)
        model.togglePlayPause()
        XCTAssertEqual(model.state, .playing)
        model.togglePlayPause()
        XCTAssertEqual(model.state, .paused)
        model.stop()
        XCTAssertEqual(model.state, .stopped)
        XCTAssertEqual(RepeatCycle.off.cycled(), .all)
        XCTAssertEqual(RepeatCycle.all.cycled(), .one)
        XCTAssertEqual(RepeatCycle.one.cycled(), .off)
        model.repeatMode = .all
        model.currentIndex = 1
        model.next()
        XCTAssertEqual(model.currentIndex, 0)
        model.setVolume(1.4)
        XCTAssertEqual(model.volume, 1)
        model.durationSecs = 20
        model.positionSecs = 3
        model.seek(by: 5)
        XCTAssertEqual(model.positionSecs, 8)
        XCTAssertEqual(formatClock(72), "01:12")
    }
}
