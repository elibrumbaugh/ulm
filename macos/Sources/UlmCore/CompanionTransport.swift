import Foundation

/// Where a companion seek or volume command should go.
public enum CompanionControlRoute: String, Equatable, Sendable {
    case local
    case spotifyAppleScript
    case spotifyWebAPI
    case youtubeBridge
    case unavailable
}

/// Pick the seek path for the active source.
public func companionSeekRoute(
    showingCompanion: Bool,
    source: ExternalSource?,
    spotifyWebAPIReady: Bool,
    youtubeBridgeConnected: Bool
) -> CompanionControlRoute {
    guard showingCompanion, let source else { return .local }
    switch source {
    case .spotify:
        return spotifyWebAPIReady ? .spotifyWebAPI : .spotifyAppleScript
    case .youtubeMusic:
        return youtubeBridgeConnected ? .youtubeBridge : .unavailable
    }
}

/// Pick the volume path for the active source.
public func companionVolumeRoute(
    showingCompanion: Bool,
    source: ExternalSource?,
    spotifyWebAPIReady: Bool,
    youtubeBridgeConnected: Bool
) -> CompanionControlRoute {
    companionSeekRoute(
        showingCompanion: showingCompanion,
        source: source,
        spotifyWebAPIReady: spotifyWebAPIReady,
        youtubeBridgeConnected: youtubeBridgeConnected
    )
}

/// True when a companion control can accept input.
public func companionControlEnabled(_ route: CompanionControlRoute) -> Bool {
    route != .unavailable
}

/// Throttle companion writes so a drag does not flood Spotify or the bridge.
public func shouldSendCompanionControl(
    now: TimeInterval,
    lastSent: TimeInterval?,
    interval: TimeInterval = 0.12,
    force: Bool
) -> Bool {
    if force { return true }
    guard let lastSent else { return true }
    return now - lastSent >= interval
}

/// Keep the chrome on the drag/pending value so a poll cannot jump the knob mid-gesture.
public func companionDisplayedValue(
    live: Double?,
    pending: Double?,
    dragging: Bool,
    dragValue: Double?
) -> Double? {
    if dragging, let dragValue { return dragValue }
    if let pending { return pending }
    return live
}

/// Drop a pending override once the live reading catches up, or after a timeout.
public func companionPendingSettled(
    live: Double?,
    pending: Double?,
    elapsed: TimeInterval,
    tolerance: Double,
    timeout: TimeInterval = 1.6
) -> Bool {
    guard let pending else { return true }
    if elapsed >= timeout { return true }
    guard let live else { return false }
    return abs(live - pending) <= tolerance
}

/// Spotify `sound volume` is 0...100.
public func spotifyVolumeFraction(_ raw: Double) -> Double {
    if raw > 1.0 {
        return min(max(raw / 100.0, 0), 1)
    }
    return min(max(raw, 0), 1)
}
