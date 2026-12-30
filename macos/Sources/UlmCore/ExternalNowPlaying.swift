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
    public var album: String
    public var durationSecs: Double?
    public var positionSecs: Double?
    public var playing: Bool
    public var volume: Double?
    public var liked: Bool?
    public var shuffle: Bool?
    public var repeatMode: CompanionRepeatMode?
    public var artworkURL: String

    public init(
        source: ExternalSource,
        title: String,
        artist: String,
        album: String = "",
        durationSecs: Double? = nil,
        positionSecs: Double? = nil,
        playing: Bool = false,
        volume: Double? = nil,
        liked: Bool? = nil,
        shuffle: Bool? = nil,
        repeatMode: CompanionRepeatMode? = nil,
        artworkURL: String = ""
    ) {
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSecs = durationSecs
        self.positionSecs = positionSecs
        self.playing = playing
        self.volume = volume
        self.liked = liked
        self.shuffle = shuffle
        self.repeatMode = repeatMode
        self.artworkURL = artworkURL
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

/// User-selected companion source. Auto keeps the previous idle-follow rule.
public enum PreferredCompanionSource: String, Equatable, Sendable, CaseIterable {
    case auto
    case local
    case spotify
    case youtubeMusic

    public var pillLabel: String {
        switch self {
        case .auto, .local: return "LOCAL"
        case .spotify: return "SPOTIFY"
        case .youtubeMusic: return "YTM"
        }
    }
}

/// Local Ulm playback always wins while playing or paused, unless the user
/// pinned a companion source.
public func companionOwner(
    localState: UlmPlayState,
    followEnabled: Bool,
    external: ExternalTrack?,
    preferred: PreferredCompanionSource = .auto
) -> CompanionOwner {
    if preferred == .local {
        return .local
    }
    if preferred == .spotify || preferred == .youtubeMusic {
        if followEnabled, let external, !external.title.isEmpty {
            if preferred == .spotify, external.source == .spotify { return .external }
            if preferred == .youtubeMusic, external.source == .youtubeMusic { return .external }
        }
        return .local
    }
    if localState == .playing || localState == .paused {
        return .local
    }
    if followEnabled, let external, !external.title.isEmpty {
        return .external
    }
    return .local
}

/// Next source in the Main-window pill cycle.
public func nextPreferredSource(
    current: PreferredCompanionSource,
    spotifyAvailable: Bool,
    youtubeAvailable: Bool
) -> PreferredCompanionSource {
    let order: [PreferredCompanionSource] = [.local, .spotify, .youtubeMusic]
    let start: PreferredCompanionSource = current == .auto ? .local : current
    guard let index = order.firstIndex(of: start) else { return .local }
    for step in 1...order.count {
        let candidate = order[(index + step) % order.count]
        switch candidate {
        case .local, .auto:
            return .local
        case .spotify:
            if spotifyAvailable { return .spotify }
        case .youtubeMusic:
            if youtubeAvailable { return .youtubeMusic }
        }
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
    var volume: Double?
    var shuffle: Bool?
    var repeatMode: CompanionRepeatMode?
    var artworkURL = ""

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
        if parts.count > 5, let rawVolume = Double(parts[5]) {
            volume = spotifyVolumeFraction(rawVolume)
        }
        if parts.count > 6 { shuffle = parseLooseBool(parts[6]) }
        if parts.count > 7 { repeatMode = CompanionRepeatMode.fromSpotify(parts[7]) }
        if parts.count > 8 { artworkURL = parts[8] }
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
            case "volume", "sound volume":
                if let rawVolume = Double(pair[1]) {
                    volume = spotifyVolumeFraction(rawVolume)
                }
            case "shuffling", "shuffle":
                shuffle = parseLooseBool(pair[1])
            case "repeating", "repeat":
                repeatMode = CompanionRepeatMode.fromSpotify(pair[1])
            case "artwork", "artwork url":
                artworkURL = pair[1]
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
        playing: playing,
        volume: volume,
        shuffle: shuffle,
        repeatMode: repeatMode,
        artworkURL: artworkURL
    )
}

func parseLooseBool(_ raw: String) -> Bool? {
    switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "true", "yes", "1": return true
    case "false", "no", "0": return false
    default: return nil
    }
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
