import XCTest
@testable import UlmCore

final class MiniMotionTests: XCTestCase {
    let screen = LogicalRect(x: 0, y: 0, width: 1440, height: 900)

    func testTopRightWindowKeepsTopRightCorner() {
        let window = LogicalRect(x: 1100, y: 700, width: 275, height: 116)
        XCTAssertEqual(miniAnchorCorner(window: window, screen: screen), .topRight)
        let next = miniFrameAnchored(window: window, size: (160, 160), corner: .topRight)
        XCTAssertEqual(next.maxX, window.maxX, accuracy: 0.001)
        XCTAssertEqual(next.maxY, window.maxY, accuracy: 0.001)
        XCTAssertEqual(next.width, 160, accuracy: 0.001)
        let centeredX = window.x + (window.width - 160) / 2
        XCTAssertNotEqual(next.x, centeredX, accuracy: 0.001)
    }

    func testBottomLeftWindowKeepsBottomLeftCorner() {
        let window = LogicalRect(x: 12, y: 16, width: 275, height: 348)
        XCTAssertEqual(miniAnchorCorner(window: window, screen: screen), .bottomLeft)
        let next = miniFrameAnchored(window: window, size: (160, 160), corner: .bottomLeft)
        XCTAssertEqual(next.x, 12, accuracy: 0.001)
        XCTAssertEqual(next.y, 16, accuracy: 0.001)
    }

    func testAnchorNeverRecenters() {
        let window = LogicalRect(x: 40, y: 40, width: 275, height: 116)
        let corner = miniAnchorCorner(window: window, screen: screen)
        let next = miniFrameAnchored(window: window, size: (96, 96), corner: corner)
        XCTAssertEqual(corner, .bottomLeft)
        XCTAssertEqual(next.x, window.x, accuracy: 0.001)
        XCTAssertEqual(next.y, window.y, accuracy: 0.001)
    }

    func testRetargetStartsFromTheLiveFrame() {
        var motion = MiniMotionRetarget(frame: LogicalRect(x: 0, y: 0, width: 275, height: 116))
        let first = motion.retarget(
            from: LogicalRect(x: 0, y: 0, width: 275, height: 116),
            to: LogicalRect(x: 100, y: 100, width: 160, height: 160)
        )
        motion.present(LogicalRect(x: 40, y: 40, width: 220, height: 140), generation: first)
        let second = motion.retarget(
            from: motion.current,
            to: LogicalRect(x: 0, y: 0, width: 275, height: 116)
        )
        XCTAssertEqual(motion.current.width, 220, accuracy: 0.001)
        XCTAssertEqual(motion.target.width, 275, accuracy: 0.001)
        XCTAssertTrue(motion.running)
        XCTAssertFalse(motion.isCurrent(first))
        XCTAssertTrue(motion.isCurrent(second))
        motion.present(LogicalRect(x: 0, y: 0, width: 275, height: 116), generation: first)
        XCTAssertEqual(motion.current.width, 220, accuracy: 0.001)
        motion.present(motion.target, generation: second)
        XCTAssertFalse(motion.running)
    }

    func testRapidRetargetDoesNotQueue() {
        var motion = MiniMotionRetarget(frame: LogicalRect(x: 10, y: 10, width: 160, height: 160))
        _ = motion.retarget(from: motion.current, to: LogicalRect(x: 10, y: 10, width: 96, height: 96))
        let latest = motion.retarget(from: motion.current, to: LogicalRect(x: 10, y: 10, width: 240, height: 240))
        XCTAssertEqual(motion.generation, latest)
        XCTAssertEqual(motion.target.width, 240, accuracy: 0.001)
        XCTAssertEqual(motion.generation, 2)
    }

    func testFiveRetargetsKeepTheLastClick() {
        var motion = MiniMotionRetarget(frame: LogicalRect(x: 0, y: 0, width: 275, height: 116))
        let frames = [
            LogicalRect(x: 80, y: 80, width: 160, height: 160),
            LogicalRect(x: 0, y: 0, width: 275, height: 116),
            LogicalRect(x: 80, y: 80, width: 160, height: 160),
            LogicalRect(x: 0, y: 0, width: 275, height: 116),
            LogicalRect(x: 80, y: 80, width: 160, height: 160),
        ]
        var last = 0
        for (index, frame) in frames.enumerated() {
            last = motion.retarget(from: motion.current, to: frame)
            motion.present(
                LogicalRect(x: 20, y: 20, width: 200 - Double(index) * 8, height: 140),
                generation: last
            )
        }
        XCTAssertEqual(motion.generation, 5)
        XCTAssertEqual(motion.target.width, 160, accuracy: 0.001)
        XCTAssertTrue(motion.isCurrent(last))
        motion.present(frames[0], generation: 1)
        XCTAssertEqual(motion.current.width, 200 - 4 * 8, accuracy: 0.001)
        motion.present(motion.target, generation: last)
        XCTAssertFalse(motion.running)
        XCTAssertEqual(motion.current.width, 160, accuracy: 0.001)
    }
}
