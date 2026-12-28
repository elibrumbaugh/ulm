import Foundation

/// Playback shortcuts must yield while a text field owns typing.
public func shouldHandlePlaybackShortcut(
    commandHeld: Bool,
    textInputFocused: Bool
) -> Bool {
    if textInputFocused { return false }
    if commandHeld { return false }
    return true
}

/// Jump-to-Track still opens with ⌘J even though other command chords pass through.
public func shouldHandleJumpShortcut(
    characters: String,
    commandHeld: Bool,
    textInputFocused: Bool
) -> Bool {
    guard characters.lowercased() == "j" else { return false }
    if textInputFocused && !commandHeld { return false }
    return commandHeld || !textInputFocused
}
