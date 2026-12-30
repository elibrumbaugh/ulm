import Foundation

/// Repeat mode reported by a companion source.
public enum CompanionRepeatMode: String, Equatable, Sendable {
    case off
    case all
    case one

    public var cycle: RepeatCycle {
        switch self {
        case .off: return .off
        case .one: return .one
        case .all: return .all
        }
    }

    public func cycled() -> CompanionRepeatMode {
        switch cycle.cycled() {
        case .off: return .off
        case .one: return .one
        case .all: return .all
        }
    }

    public static func from(cycle: RepeatCycle) -> CompanionRepeatMode {
        switch cycle {
        case .off: return .off
        case .one: return .one
        case .all: return .all
        }
    }

    /// Spotify Web API `repeat_state`: `off`, `context`, or `track`.
    public static func fromSpotify(_ raw: String?) -> CompanionRepeatMode {
        switch (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "track", "one": return .one
        case "context", "all", "true": return .all
        default: return .off
        }
    }

    public var spotifyAPIValue: String {
        switch self {
        case .off: return "off"
        case .all: return "context"
        case .one: return "track"
        }
    }

    /// YouTube Music reports `off`, `all`, or `one`.
    public static func fromYtm(_ raw: String?) -> CompanionRepeatMode {
        switch (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "one", "repeat one", "repeat-one": return .one
        case "all", "repeat all", "repeat-all", "on": return .all
        default: return .off
        }
    }
}

/// Which compact chrome the keys currently belong to.
public enum CompanionControlSource: String, Equatable, Sendable {
    case local
    case spotify
    case youtubeMusic
}

/// Enablement and routing for one compact-player control.
public struct CompanionControlSlot: Equatable, Sendable {
    public var enabled: Bool
    public var tooltip: String?

    public init(enabled: Bool, tooltip: String? = nil) {
        self.enabled = enabled
        self.tooltip = tooltip
    }
}

/// Honest enablement for every main-window and playlist control.
public struct CompanionControlMatrix: Equatable, Sendable {
    public var source: CompanionControlSource
    public var play: CompanionControlSlot
    public var pause: CompanionControlSlot
    public var stop: CompanionControlSlot
    public var previous: CompanionControlSlot
    public var next: CompanionControlSlot
    public var seek: CompanionControlSlot
    public var volume: CompanionControlSlot
    public var shuffle: CompanionControlSlot
    public var `repeat`: CompanionControlSlot
    public var equalizer: CompanionControlSlot
    public var playlist: CompanionControlSlot
    public var open: CompanionControlSlot
    public var like: CompanionControlSlot
    public var visualizer: CompanionControlSlot
    public var playlistAdd: CompanionControlSlot
    public var playlistRemove: CompanionControlSlot
    public var playlistClear: CompanionControlSlot
    public var sourcePill: CompanionControlSlot

    public init(
        source: CompanionControlSource,
        play: CompanionControlSlot,
        pause: CompanionControlSlot,
        stop: CompanionControlSlot,
        previous: CompanionControlSlot,
        next: CompanionControlSlot,
        seek: CompanionControlSlot,
        volume: CompanionControlSlot,
        shuffle: CompanionControlSlot,
        repeat repeatSlot: CompanionControlSlot,
        equalizer: CompanionControlSlot,
        playlist: CompanionControlSlot,
        open: CompanionControlSlot,
        like: CompanionControlSlot,
        visualizer: CompanionControlSlot,
        playlistAdd: CompanionControlSlot,
        playlistRemove: CompanionControlSlot,
        playlistClear: CompanionControlSlot,
        sourcePill: CompanionControlSlot
    ) {
        self.source = source
        self.play = play
        self.pause = pause
        self.stop = stop
        self.previous = previous
        self.next = next
        self.seek = seek
        self.volume = volume
        self.shuffle = shuffle
        self.repeat = repeatSlot
        self.equalizer = equalizer
        self.playlist = playlist
        self.open = open
        self.like = like
        self.visualizer = visualizer
        self.playlistAdd = playlistAdd
        self.playlistRemove = playlistRemove
        self.playlistClear = playlistClear
        self.sourcePill = sourcePill
    }
}

public let companionEqTooltip = "EQ applies to local audio only."
public let companionPlaylistEditTooltip = "Playlist editing is for local files; YouTube Music/Spotify lists are read-only."
public let companionShuffleUnavailableTooltip = "Shuffle is not available for this source."
public let companionRepeatUnavailableTooltip = "Repeat is not available for this source."
public let companionSeekUnavailableTooltip = "Seek is not available for this source."
public let companionVolumeUnavailableTooltip = "Volume is not available for this source."
public let companionLikeUnavailableTooltip = "Like is not available for this source."

/// Build the control-enablement matrix for the active source.
public func companionControlMatrix(
    showingCompanion: Bool,
    source: ExternalSource?,
    spotifyWebAPIReady: Bool,
    spotifyAppleScriptAvailable: Bool,
    youtubeBridgeConnected: Bool,
    youtubeJavaScriptAvailable: Bool,
    likeEnabled: Bool,
    seekEnabled: Bool,
    volumeEnabled: Bool
) -> CompanionControlMatrix {
    let resolved: CompanionControlSource
    if showingCompanion, source == .spotify {
        resolved = .spotify
    } else if showingCompanion, source == .youtubeMusic {
        resolved = .youtubeMusic
    } else {
        resolved = .local
    }

    let on = CompanionControlSlot(enabled: true)
    switch resolved {
    case .local:
        return CompanionControlMatrix(
            source: .local,
            play: on,
            pause: on,
            stop: on,
            previous: on,
            next: on,
            seek: on,
            volume: on,
            shuffle: on,
            repeat: on,
            equalizer: on,
            playlist: on,
            open: on,
            like: CompanionControlSlot(enabled: false, tooltip: companionLikeUnavailableTooltip),
            visualizer: on,
            playlistAdd: on,
            playlistRemove: on,
            playlistClear: on,
            sourcePill: on
        )
    case .spotify:
        let shuffleOn = spotifyWebAPIReady || spotifyAppleScriptAvailable
        let repeatOn = shuffleOn
        return CompanionControlMatrix(
            source: .spotify,
            play: on,
            pause: on,
            stop: on,
            previous: on,
            next: on,
            seek: CompanionControlSlot(
                enabled: seekEnabled,
                tooltip: seekEnabled ? nil : companionSeekUnavailableTooltip
            ),
            volume: CompanionControlSlot(
                enabled: volumeEnabled,
                tooltip: volumeEnabled ? nil : companionVolumeUnavailableTooltip
            ),
            shuffle: CompanionControlSlot(
                enabled: shuffleOn,
                tooltip: shuffleOn ? nil : companionShuffleUnavailableTooltip
            ),
            repeat: CompanionControlSlot(
                enabled: repeatOn,
                tooltip: repeatOn ? nil : companionRepeatUnavailableTooltip
            ),
            equalizer: CompanionControlSlot(enabled: false, tooltip: companionEqTooltip),
            playlist: on,
            open: on,
            like: CompanionControlSlot(
                enabled: likeEnabled,
                tooltip: likeEnabled ? nil : companionLikeUnavailableTooltip
            ),
            visualizer: on,
            playlistAdd: CompanionControlSlot(enabled: false, tooltip: companionPlaylistEditTooltip),
            playlistRemove: CompanionControlSlot(enabled: false, tooltip: companionPlaylistEditTooltip),
            playlistClear: CompanionControlSlot(enabled: false, tooltip: companionPlaylistEditTooltip),
            sourcePill: on
        )
    case .youtubeMusic:
        let shuffleOn = youtubeBridgeConnected || youtubeJavaScriptAvailable
        return CompanionControlMatrix(
            source: .youtubeMusic,
            play: on,
            pause: on,
            stop: on,
            previous: on,
            next: on,
            seek: CompanionControlSlot(
                enabled: seekEnabled,
                tooltip: seekEnabled ? nil : companionSeekUnavailableTooltip
            ),
            volume: CompanionControlSlot(
                enabled: volumeEnabled,
                tooltip: volumeEnabled ? nil : companionVolumeUnavailableTooltip
            ),
            shuffle: CompanionControlSlot(
                enabled: shuffleOn,
                tooltip: shuffleOn ? nil : companionShuffleUnavailableTooltip
            ),
            repeat: CompanionControlSlot(
                enabled: shuffleOn,
                tooltip: shuffleOn ? nil : companionRepeatUnavailableTooltip
            ),
            equalizer: CompanionControlSlot(enabled: false, tooltip: companionEqTooltip),
            playlist: on,
            open: on,
            like: CompanionControlSlot(
                enabled: likeEnabled,
                tooltip: likeEnabled ? nil : companionLikeUnavailableTooltip
            ),
            visualizer: on,
            playlistAdd: CompanionControlSlot(enabled: false, tooltip: companionPlaylistEditTooltip),
            playlistRemove: CompanionControlSlot(enabled: false, tooltip: companionPlaylistEditTooltip),
            playlistClear: CompanionControlSlot(enabled: false, tooltip: companionPlaylistEditTooltip),
            sourcePill: on
        )
    }
}

/// Sum known durations. Unknown rows are skipped; a fully unknown list is `nil`.
public func companionPlaylistTotalSecs(_ durations: [Double?]) -> Double? {
    let known = durations.compactMap { value -> Double? in
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }
    guard !known.isEmpty else { return nil }
    return known.reduce(0, +)
}

/// Footer clock for a companion or local list. Hidden (`nil`) when nothing is known.
public func companionPlaylistTotalLabel(_ durations: [Double?]) -> String? {
    guard let total = companionPlaylistTotalSecs(durations) else { return nil }
    return formatClock(total)
}

/// Drop YouTube Music chrome strings that are not a playlist or album name.
public func sanitizedCompanionListTitle(_ raw: String, fallback: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return fallback }
    let folded = trimmed.lowercased()
    let banned = [
        "autoplay is on",
        "autoplay is off",
        "autoplay",
        "up next",
        "queue",
    ]
    if banned.contains(folded) { return fallback }
    if folded.hasPrefix("autoplay") { return fallback }
    return trimmed
}

/// Locate the unpacked YouTube Music bridge folder for Settings.
public func ytmBridgeFolderCandidates(
    bundleResourcePath: String?,
    bundleParentPath: String?,
    currentDirectory: String
) -> [String] {
    var paths: [String] = []
    if let bundleResourcePath, !bundleResourcePath.isEmpty {
        paths.append((bundleResourcePath as NSString).appendingPathComponent("extensions/ytm-bridge"))
    }
    if let bundleParentPath, !bundleParentPath.isEmpty {
        paths.append((bundleParentPath as NSString).appendingPathComponent("extensions/ytm-bridge"))
    }
    paths.append((currentDirectory as NSString).appendingPathComponent("extensions/ytm-bridge"))
    paths.append((currentDirectory as NSString).appendingPathComponent("../extensions/ytm-bridge"))
    return paths
}
