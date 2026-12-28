import Foundation

/// Honest EQ chrome while Ulm is following Spotify or YouTube Music.
public struct CompanionEqState: Equatable, Sendable {
    /// Local 10-band DSP is not in the companion path.
    public var localAudioOnly: Bool
    /// Sliders and presets accept input.
    public var slidersEnabled: Bool
    /// Understated indicator copy, if any.
    public var indicator: String?

    public init(localAudioOnly: Bool, slidersEnabled: Bool, indicator: String?) {
        self.localAudioOnly = localAudioOnly
        self.slidersEnabled = slidersEnabled
        self.indicator = indicator
    }
}

/// EQ is local-audio only whenever Main is showing a companion source.
public func companionEqState(showingCompanion: Bool) -> CompanionEqState {
    if showingCompanion {
        return CompanionEqState(
            localAudioOnly: true,
            slidersEnabled: false,
            indicator: "LOCAL AUDIO ONLY"
        )
    }
    return CompanionEqState(localAudioOnly: false, slidersEnabled: true, indicator: nil)
}

/// Whether companion playback should hide the EQ window.
public func shouldAutoHideEq(
    showingCompanion: Bool,
    autoHideEnabled: Bool,
    eqVisible: Bool
) -> Bool {
    showingCompanion && autoHideEnabled && eqVisible
}

/// Restore EQ after companion playback ends, if auto-hide took it away.
public func shouldRestoreEq(
    showingCompanion: Bool,
    autoHideEnabled: Bool,
    hiddenByCompanion: Bool
) -> Bool {
    !showingCompanion && autoHideEnabled && hiddenByCompanion
}
