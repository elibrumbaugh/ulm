import AppKit
import Foundation
import MediaPlayer
import UlmCore

/// Hardware media keys and the macOS Now Playing centre.
final class NowPlayingBridge {
    private weak var controller: PlayerController?

    func install(controller: PlayerController) {
        self.controller = controller
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            self?.controller?.playLocalOrCompanion()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.controller?.pauseLocalOrCompanion()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.controller?.playPause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.controller?.nextTrack()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.controller?.previousTrack()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard
                let self,
                let seek = event as? MPChangePlaybackPositionCommandEvent
            else {
                return .commandFailed
            }
            _ = self.controller?.engine.seek(seconds: seek.positionTime)
            self.controller?.refresh()
            return .success
        }
        publish()
    }

    func publish() {
        guard let controller else { return }
        var info: [String: Any] = [:]
        let title = controller.displayTitle
        info[MPMediaItemPropertyTitle] = title.isEmpty ? "Ulm" : title
        let artist = controller.showingCompanion ? (controller.companion?.artist ?? "") : controller.engine.artist
        if !artist.isEmpty {
            info[MPMediaItemPropertyArtist] = artist
        }
        if let duration = controller.displayDuration, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = controller.displayPosition ?? 0
        let playing = controller.showingCompanion
            ? (controller.companion?.playing ?? false)
            : controller.engine.state == .playing
        info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if #available(macOS 10.12.2, *) {
            if controller.showingCompanion {
                MPNowPlayingInfoCenter.default().playbackState =
                    (controller.companion?.playing ?? false) ? .playing : .paused
            } else {
                switch controller.engine.state {
                case .playing:
                    MPNowPlayingInfoCenter.default().playbackState = .playing
                case .paused:
                    MPNowPlayingInfoCenter.default().playbackState = .paused
                default:
                    MPNowPlayingInfoCenter.default().playbackState = .stopped
                }
            }
        }
    }
}
