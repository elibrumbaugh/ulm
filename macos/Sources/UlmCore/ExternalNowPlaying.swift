import Foundation

/// External companion source shown when local Ulm playback is idle.
public enum ExternalSource: String, Equatable, Sendable {
    case spotify
    case youtubeMusic

    public var label: String {
        switch self {
        case .spotify: return "SPOTIFY"
        case .youtubeMusic: return "YT MUSIC"
        }
    }
}

/// One companion track mirrored from Spotify or YouTube Music.
public struct ExternalTrack: Equatable, Sendable {
    public var source: ExternalSource
    public var title: String
    public var artist: String
    public var durationSecs: Double?
    public var positionSecs: Double?
    public var playing: Bool

    public init(
        source: ExternalSource,
        title: String,
        artist: String,
        durationSecs: Double? = nil,
        positionSecs: Double? = nil,
        playing: Bool = false
    ) {
        self.source = source
        self.title = title
        self.artist = artist
        self.durationSecs = durationSecs
        self.positionSecs = positionSecs
        self.playing = playing
    }

    public var sourceLine: String {
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if artist.isEmpty {
            return source.label
        }
        return "\(source.label) · \(artist)"
    }
}

/// Who owns the compact Main window readout.
public enum CompanionOwner: Equatable, Sendable {
    case local
    case external
}

/// Local Ulm playback always wins while playing or paused.
public func companionOwner(
    localState: UlmPlayState,
    followEnabled: Bool,
    external: ExternalTrack?
) -> CompanionOwner {
    if localState == .playing || localState == .paused {
        return .local
    }
    if followEnabled, let external, !external.title.isEmpty {
        return .external
    }
    return .local
}

/// Parse a Spotify AppleScript dump.
///
/// Accepts either `playing|Title|Artist|234000|12.5` or labelled lines.
/// Spotify reports duration in milliseconds.
public func parseSpotifyOutput(_ raw: String) -> ExternalTrack? {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }

    var state = ""
    var title = ""
    var artist = ""
    var durationMs: Double?
    var position: Double?

    if text.contains("|") {
        let parts = text.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard parts.count >= 3 else { return nil }
        state = parts[0]
        title = parts[1]
        artist = parts[2]
        if parts.count > 3 { durationMs = Double(parts[3]) }
        if parts.count > 4 { position = Double(parts[4]) }
    } else {
        for line in text.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard pair.count == 2 else { continue }
            switch pair[0].lowercased() {
            case "state", "player state":
                state = pair[1]
            case "name", "title":
                title = pair[1]
            case "artist":
                artist = pair[1]
            case "duration":
                durationMs = Double(pair[1])
            case "position", "player position":
                position = Double(pair[1])
            default:
                break
            }
        }
    }

    guard !title.isEmpty else { return nil }
    let durationSecs = durationMs.map { $0 > 1000 ? $0 / 1000 : $0 }
    let playing = state.lowercased().contains("playing")
    return ExternalTrack(
        source: .spotify,
        title: title,
        artist: artist,
        durationSecs: durationSecs,
        positionSecs: position,
        playing: playing
    )
}

/// Parse a YouTube Music tab or window title into title and artist.
public func parseYouTubeMusicTitle(_ raw: String) -> (title: String, artist: String)? {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }

    let suffixes = [
        " - YouTube Music",
        " — YouTube Music",
        " | YouTube Music",
        " - youtube music",
    ]
    for suffix in suffixes where text.lowercased().hasSuffix(suffix.lowercased()) {
        text = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if text.lowercased() == "youtube music" {
        return nil
    }

    let separators = [" - ", " — ", " – ", " | "]
    for separator in separators {
        if let range = text.range(of: separator) {
            let left = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !right.isEmpty {
                return (left, right)
            }
        }
    }
    return (text, "")
}

/// Session-scoped Automation denial. Once denied, do not re-prompt.
public struct PermissionBackoff: Equatable, Sendable {
    public private(set) var denied: Set<String> = []

    public init() {}

    public mutating func recordDenial(_ source: String) {
        denied.insert(source)
    }

    public func isDenied(_ source: String) -> Bool {
        denied.contains(source)
    }

    public var settingsNote: String? {
        guard !denied.isEmpty else { return nil }
        let names = denied.sorted().joined(separator: ", ")
        return "Automation denied for \(names). Enable Ulm in System Settings › Privacy › Automation."
    }
}

/// AppleScript / Apple Event not authorized.
public let appleEventNotAuthorized = -1743

public func isAutomationDenied(_ errorNumber: Int?) -> Bool {
    errorNumber == appleEventNotAuthorized || errorNumber == -10004
}
