import XCTest
@testable import UlmCore

final class KeyboardFocusTests: XCTestCase {
    func testPlaybackShortcutsYieldToTextFields() {
        XCTAssertTrue(shouldHandlePlaybackShortcut(commandHeld: false, textInputFocused: false))
        XCTAssertFalse(shouldHandlePlaybackShortcut(commandHeld: false, textInputFocused: true))
        XCTAssertFalse(shouldHandlePlaybackShortcut(commandHeld: true, textInputFocused: false))
        XCTAssertFalse(shouldHandlePlaybackShortcut(commandHeld: true, textInputFocused: true))
    }

    func testJumpShortcutAllowsCommandJEvenFromSettings() {
        XCTAssertTrue(shouldHandleJumpShortcut(characters: "j", commandHeld: false, textInputFocused: false))
        XCTAssertFalse(shouldHandleJumpShortcut(characters: "j", commandHeld: false, textInputFocused: true))
        XCTAssertTrue(shouldHandleJumpShortcut(characters: "j", commandHeld: true, textInputFocused: true))
        XCTAssertFalse(shouldHandleJumpShortcut(characters: "l", commandHeld: false, textInputFocused: false))
    }

    func testOnlyKeyVisibleWindowOwnsTextInput() {
        XCTAssertTrue(keyWindowOwnsTextInput(windowIsKey: true, windowIsVisible: true, responderIsText: true))
        XCTAssertFalse(keyWindowOwnsTextInput(windowIsKey: false, windowIsVisible: true, responderIsText: true))
        XCTAssertFalse(keyWindowOwnsTextInput(windowIsKey: true, windowIsVisible: false, responderIsText: true))
        XCTAssertFalse(keyWindowOwnsTextInput(windowIsKey: true, windowIsVisible: true, responderIsText: false))
    }
}
