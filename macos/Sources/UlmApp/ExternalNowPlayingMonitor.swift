import AppKit
import Foundation
import UlmCore

/// Polls already-running Spotify and YouTube Music sessions. Never launches them.
final class ExternalNowPlayingMonitor {
    private let queue = DispatchQueue(label: "design.ulm.companion", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var backoff = PermissionBackoff()
    private(set) var latest: ExternalTrack?
    var onUpdate: ((ExternalTrack?) -> Void)?

    var permissionNote: String? { backoff.settingsNote }

    func start() {
        stop()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.4, repeating: 1.5)
        timer.setEventHandler { [weak self] in
            self?.poll()
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func playPause() {
        queue.async { [weak self] in
            self?.sendTransport(.playPause)
        }
    }

    func next() {
        queue.async { [weak self] in
            self?.sendTransport(.next)
        }
    }

    func previous() {
        queue.async { [weak self] in
            self?.sendTransport(.previous)
        }
    }

    private enum Transport { case playPause, next, previous }

    private func poll() {
        let running = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        var track: ExternalTrack?
        if running.contains("com.spotify.client"), !backoff.isDenied("spotify") {
            track = readSpotify()
        }
        if track == nil {
            track = readYouTubeMusic(running: running)
        }
        latest = track
        DispatchQueue.main.async { [weak self] in
            self?.onUpdate?(track)
        }
    }

    private func sendTransport(_ command: Transport) {
        guard let latest else { return }
        switch latest.source {
        case .spotify:
            guard isRunning("com.spotify.client"), !backoff.isDenied("spotify") else { return }
            let verb: String
            switch command {
            case .playPause: verb = "playpause"
            case .next: verb = "next track"
            case .previous: verb = "previous track"
            }
            _ = runScript(
                source: "spotify",
                """
                tell application "Spotify"
                  \(verb)
                end tell
                """
            )
        case .youtubeMusic:
            sendYouTubeTransport(command)
        }
        poll()
    }

    private func readSpotify() -> ExternalTrack? {
        guard let raw = runScript(
            source: "spotify",
            """
            tell application "Spotify"
              set playerState to player state as string
              set trackName to name of current track
              set trackArtist to artist of current track
              set trackDuration to duration of current track
              set trackPosition to player position
              return playerState & "|" & trackName & "|" & trackArtist & "|" & trackDuration & "|" & trackPosition
            end tell
            """
        ) else {
            return nil
        }
        return parseSpotifyOutput(raw)
    }

    private func readYouTubeMusic(running: Set<String>) -> ExternalTrack? {
        for browser in Self.browsers where running.contains(browser.bundle) {
            if backoff.isDenied(browser.source) { continue }
            if let track = readYouTubeTab(browser) {
                return track
            }
        }
        return nil
    }

    private func sendYouTubeTransport(_ command: Transport) {
        let running = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        for browser in Self.browsers where running.contains(browser.bundle) {
            if backoff.isDenied(browser.source) { continue }
            let js: String
            switch command {
            case .playPause:
                js = "document.querySelector('#play-pause-button, .play-pause-button, ytmusic-player-bar #play-pause-button')?.click()"
            case .next:
                js = "document.querySelector('.next-button, ytmusic-player-bar .next-button')?.click()"
            case .previous:
                js = "document.querySelector('.previous-button, ytmusic-player-bar .previous-button')?.click()"
            }
            if executeYouTubeJS(browser, js) != nil {
                return
            }
        }
    }

    private func readYouTubeTab(_ browser: BrowserTarget) -> ExternalTrack? {
        guard let raw = runScript(source: browser.source, browser.tabScript) else {
            return nil
        }
        let parts = raw.split(separator: "\t", maxSplits: 1).map(String.init)
        guard let titleRaw = parts.first, let parsed = parseYouTubeMusicTitle(titleRaw) else {
            return nil
        }
        var playing = false
        var position: Double?
        var duration: Double?
        if let js = executeYouTubeJS(
            browser,
            """
            (function(){
              const bar = document.querySelector('ytmusic-player-bar');
              if (!bar) return '';
              const title = bar.querySelector('.title')?.textContent || '';
              const artist = bar.querySelector('.byline')?.textContent || '';
              const time = bar.querySelector('.time-info')?.textContent || '';
              const playing = !bar.querySelector('#play-pause-button[aria-label*=\"Pause\"], .play-pause-button[title*=\"Pause\"]');
              return title + '\\t' + artist + '\\t' + time + '\\t' + playing;
            })()
            """
        ) {
            let bits = js.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if bits.count >= 1, !bits[0].isEmpty {
                let artist = bits.count > 1 ? bits[1].components(separatedBy: "•").first?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? parsed.artist : parsed.artist
                if bits.count > 2 {
                    let times = bits[2].split(separator: "/").map {
                        $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    if times.count == 2 {
                        position = parseClock(times[0])
                        duration = parseClock(times[1])
                    }
                }
                if bits.count > 3 {
                    playing = bits[3].lowercased().contains("true")
                }
                return ExternalTrack(
                    source: .youtubeMusic,
                    title: bits[0],
                    artist: artist.isEmpty ? parsed.artist : artist,
                    durationSecs: duration,
                    positionSecs: position,
                    playing: playing
                )
            }
        }
        return ExternalTrack(
            source: .youtubeMusic,
            title: parsed.title,
            artist: parsed.artist,
            playing: false
        )
    }

    private func executeYouTubeJS(_ browser: BrowserTarget, _ javascript: String) -> String? {
        runScript(source: browser.source, browser.jsScript(javascript))
    }

    private func runScript(source: String, _ body: String) -> String? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: body) else { return nil }
        let result = script.executeAndReturnError(&error)
        if let error {
            let number = error[NSAppleScript.errorNumber] as? Int
            if isAutomationDenied(number) {
                backoff.recordDenial(source)
            }
            return nil
        }
        return result.stringValue
    }

    private func isRunning(_ bundle: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundle }
    }

    private struct BrowserTarget {
        var bundle: String
        var source: String
        var tabScript: String
        var jsWrapper: (String) -> String

        func jsScript(_ javascript: String) -> String {
            jsWrapper(javascript)
        }
    }

    private static let browsers: [BrowserTarget] = [
        chromeLike(bundle: "com.google.Chrome", app: "Google Chrome", source: "chrome"),
        chromeLike(bundle: "company.thebrowser.Browser", app: "Arc", source: "arc"),
        chromeLike(bundle: "com.brave.Browser", app: "Brave Browser", source: "brave"),
        chromeLike(bundle: "com.microsoft.edgemac", app: "Microsoft Edge", source: "edge"),
        BrowserTarget(
            bundle: "com.apple.Safari",
            source: "safari",
            tabScript: """
            tell application "Safari"
              repeat with w in windows
                repeat with t in tabs of w
                  set u to URL of t
                  if u contains "music.youtube.com" then
                    return (name of t) & tab & u
                  end if
                end repeat
              end repeat
              return ""
            end tell
            """,
            jsWrapper: { js in
                """
                tell application "Safari"
                  repeat with w in windows
                    repeat with t in tabs of w
                      set u to URL of t
                      if u contains "music.youtube.com" then
                        return do JavaScript "\(js.replacingOccurrences(of: "\"", with: "\\\""))" in t
                      end if
                    end repeat
                  end repeat
                  return ""
                end tell
                """
            }
        ),
    ]

    private static func chromeLike(bundle: String, app: String, source: String) -> BrowserTarget {
        BrowserTarget(
            bundle: bundle,
            source: source,
            tabScript: """
            tell application "\(app)"
              repeat with w in windows
                repeat with t in tabs of w
                  set u to URL of t
                  if u contains "music.youtube.com" then
                    return (title of t) & tab & u
                  end if
                end repeat
              end repeat
              return ""
            end tell
            """,
            jsWrapper: { js in
                """
                tell application "\(app)"
                  repeat with w in windows
                    repeat with t in tabs of w
                      set u to URL of t
                      if u contains "music.youtube.com" then
                        return execute t javascript "\(js.replacingOccurrences(of: "\"", with: "\\\""))"
                      end if
                    end repeat
                  end repeat
                  return ""
                end tell
                """
            }
        )
    }
}

private func parseClock(_ text: String) -> Double? {
    let parts = text.split(separator: ":").compactMap { Double($0) }
    if parts.count == 2 {
        return parts[0] * 60 + parts[1]
    }
    if parts.count == 3 {
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }
    return nil
}
