import Foundation

/// Which compact file panel the shell is presenting.
public enum FilePanelKind: String, Sendable {
    case open
    case add
    case skin
}

/// Testable configuration for `NSOpenPanel`. Filename extensions are converted
/// to `UTType` values by the AppKit shell; an empty extension list means the
/// panel should keep its default "any file" policy rather than assigning `[]`
/// through a deprecated API.
public struct FilePanelConfiguration: Equatable, Sendable {
    public var kind: FilePanelKind
    public var message: String
    public var prompt: String
    public var allowsMultipleSelection: Bool
    public var canChooseDirectories: Bool
    public var canChooseFiles: Bool
    public var filenameExtensions: [String]
    public var includeFolders: Bool

    public init(
        kind: FilePanelKind,
        message: String,
        prompt: String,
        allowsMultipleSelection: Bool,
        canChooseDirectories: Bool,
        canChooseFiles: Bool,
        filenameExtensions: [String],
        includeFolders: Bool
    ) {
        self.kind = kind
        self.message = message
        self.prompt = prompt
        self.allowsMultipleSelection = allowsMultipleSelection
        self.canChooseDirectories = canChooseDirectories
        self.canChooseFiles = canChooseFiles
        self.filenameExtensions = filenameExtensions
        self.includeFolders = includeFolders
    }
}

public enum CompactFileTypes {
    public static let audio = ["mp3", "flac", "aac", "m4a", "ogg", "wav", "aiff", "aif"]
    public static let playlist = ["m3u", "m3u8", "pls"]
    public static let skin = ["wsz", "ulmskin", "zip"]

    public static var openable: [String] { audio + playlist + skin }
}

public func filePanelConfiguration(for kind: FilePanelKind) -> FilePanelConfiguration {
    switch kind {
    case .open:
        return FilePanelConfiguration(
            kind: .open,
            message: "Open audio files or playlists",
            prompt: "Open",
            allowsMultipleSelection: true,
            canChooseDirectories: true,
            canChooseFiles: true,
            filenameExtensions: CompactFileTypes.openable,
            includeFolders: true
        )
    case .add:
        return FilePanelConfiguration(
            kind: .add,
            message: "Add files or folders to the playlist",
            prompt: "Add",
            allowsMultipleSelection: true,
            canChooseDirectories: true,
            canChooseFiles: true,
            filenameExtensions: CompactFileTypes.audio + CompactFileTypes.playlist,
            includeFolders: true
        )
    case .skin:
        return FilePanelConfiguration(
            kind: .skin,
            message: "Load a user-supplied .wsz archive or ulm-skin directory",
            prompt: "Load",
            allowsMultipleSelection: false,
            canChooseDirectories: true,
            canChooseFiles: true,
            filenameExtensions: CompactFileTypes.skin,
            includeFolders: true
        )
    }
}
