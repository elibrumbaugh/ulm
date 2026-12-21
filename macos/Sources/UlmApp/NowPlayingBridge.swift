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
            _ = self?.controller?.engine.play()
            self?.controller?.refresh()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            _ = self?.controller?.engine.pause()
            self?.controller?.refresh()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.controller?.playPause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            _ = self?.controller?.engine.next()
            self?.controller?.refresh()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            _ = self?.controller?.engine.previous()
            self?.controller?.refresh()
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
        let title = controller.engine.title
        info[MPMediaItemPropertyTitle] = title.isEmpty ? "Ulm" : title
        let artist = controller.engine.artist
        if !artist.isEmpty {
            info[MPMediaItemPropertyArtist] = artist
        }
        let duration = controller.engine.durationSecs
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = controller.engine.positionSecs
        info[MPNowPlayingInfoPropertyPlaybackRate] = controller.engine.state == .playing ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if #available(macOS 10.12.2, *) {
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
