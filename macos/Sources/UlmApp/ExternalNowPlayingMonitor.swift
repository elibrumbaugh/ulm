import AppKit
import Foundation
import UlmCore

/// Polls already-running Spotify and YouTube Music sessions. Never launches them.
final class ExternalNowPlayingMonitor {
    private let queue = DispatchQueue(label: "design.ulm.companion", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var backoff = PermissionBackoff()
    private(set) var latest: ExternalTrack?
    private(set) var latestSpotify: ExternalTrack?
    private(set) var latestYouTube: ExternalTrack?
    var preferred: PreferredCompanionSource = .auto
    var ytmBridge: YtmBridgeServer?
    var onUpdate: ((ExternalTrack?) -> Void)?

    var permissionNote: String? { backoff.settingsNote }

    var spotifyAvailable: Bool { latestSpotify != nil }
    var youtubeAvailable: Bool { latestYouTube != nil || (ytmBridge?.connected ?? false) }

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

    func seek(seconds: Double) {
        queue.async { [weak self] in
            self?.sendSeek(seconds)
        }
    }

    func setVolume(_ volume: Double) {
        queue.async { [weak self] in
            self?.sendVolume(volume)
        }
    }

    func toggleLike() {
        queue.async { [weak self] in
            self?.sendLike()
        }
    }

    func playQueueIndex(_ index: Int) {
        queue.async { [weak self] in
            self?.sendPlayQueue(index)
        }
    }

    func stopPlayback() {
        queue.async { [weak self] in
            self?.sendStop()
        }
    }

    func toggleShuffle() {
        queue.async { [weak self] in
            self?.sendShuffleToggle()
        }
    }

    func cycleRepeat() {
        queue.async { [weak self] in
            self?.sendRepeatCycle()
        }
    }

    func focusActiveSource() {
        queue.async { [weak self] in
            self?.bringSourceForward()
        }
    }

    private enum Transport { case playPause, next, previous, pause }

    private func poll() {
        let running = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        var spotify: ExternalTrack?
        if running.contains("com.spotify.client"), !backoff.isDenied("spotify") {
            spotify = readSpotify()
        }
        var youtube = ytmBridge?.latestTrack
        if youtube == nil {
            youtube = readYouTubeMusic(running: running)
        }
        latestSpotify = spotify
        latestYouTube = youtube
        let track = pickTrack(spotify: spotify, youtube: youtube)
        latest = track
        DispatchQueue.main.async { [weak self] in
            self?.onUpdate?(track)
        }
    }

    private func pickTrack(spotify: ExternalTrack?, youtube: ExternalTrack?) -> ExternalTrack? {
        switch preferred {
        case .local:
            return nil
        case .spotify:
            return spotify ?? youtube
        case .youtubeMusic:
            return youtube ?? spotify
        case .auto:
            return spotify ?? youtube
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
            case .pause: verb = "pause"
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
            if ytmBridge?.connected == true {
                switch command {
                case .playPause: ytmBridge?.send(YtmBridgeCommand(action: "playPause"))
                case .next: ytmBridge?.send(YtmBridgeCommand(action: "next"))
                case .previous: ytmBridge?.send(YtmBridgeCommand(action: "previous"))
                case .pause: ytmBridge?.send(YtmBridgeCommand(action: "pause"))
                }
            } else {
                sendYouTubeTransport(command)
            }
        }
        poll()
    }

    private func sendSeek(_ seconds: Double) {
        guard let latest else { return }
        switch latest.source {
        case .spotify:
            _ = runScript(
                source: "spotify",
                """
                tell application "Spotify"
                  set player position to \(seconds)
                end tell
                """
            )
        case .youtubeMusic:
            if ytmBridge?.connected == true {
                ytmBridge?.send(YtmBridgeCommand(action: "seek", position: seconds))
            }
        }
    }

    private func sendVolume(_ volume: Double) {
        guard let latest else { return }
        let clamped = min(max(volume, 0), 1)
        switch latest.source {
        case .spotify:
            let pct = Int((clamped * 100).rounded())
            _ = runScript(
                source: "spotify",
                """
                tell application "Spotify"
                  set sound volume to \(pct)
                end tell
                """
            )
        case .youtubeMusic:
            if ytmBridge?.connected == true {
                ytmBridge?.send(YtmBridgeCommand(action: "volume", volume: clamped))
            }
        }
    }

    private func sendStop() {
        guard let latest else { return }
        switch latest.source {
        case .spotify:
            guard isRunning("com.spotify.client"), !backoff.isDenied("spotify") else { return }
            _ = runScript(
                source: "spotify",
                """
                tell application "Spotify"
                  pause
                  set player position to 0
                end tell
                """
            )
        case .youtubeMusic:
            if ytmBridge?.connected == true {
                ytmBridge?.send(YtmBridgeCommand(action: "stop"))
            } else {
                sendYouTubeStop()
            }
        }
        poll()
    }

    private func sendShuffleToggle() {
        guard let latest else { return }
        switch latest.source {
        case .spotify:
            guard isRunning("com.spotify.client"), !backoff.isDenied("spotify") else { return }
            _ = runScript(
                source: "spotify",
                """
                tell application "Spotify"
                  set shuffling to not shuffling
                end tell
                """
            )
        case .youtubeMusic:
            if ytmBridge?.connected == true {
                ytmBridge?.send(YtmBridgeCommand(action: "shuffle"))
            } else {
                sendYouTubeJSClick("document.querySelector(\"ytmusic-player-bar .shuffle, ytmusic-player-bar [aria-label*='Shuffle']\")?.click()")
            }
        }
        poll()
    }

    private func sendRepeatCycle() {
        guard let latest else { return }
        switch latest.source {
        case .spotify:
            guard isRunning("com.spotify.client"), !backoff.isDenied("spotify") else { return }
            _ = runScript(
                source: "spotify",
                """
                tell application "Spotify"
                  set repeating to not repeating
                end tell
                """
            )
        case .youtubeMusic:
            if ytmBridge?.connected == true {
                ytmBridge?.send(YtmBridgeCommand(action: "repeat"))
            } else {
                sendYouTubeJSClick("document.querySelector(\"ytmusic-player-bar .repeat, ytmusic-player-bar [aria-label*='Repeat']\")?.click()")
            }
        }
        poll()
    }

    private func sendYouTubeStop() {
        sendYouTubeJSClick(
            "(function(){ const v=document.querySelector('video'); if(v){ v.pause(); v.currentTime=0; } else { document.querySelector('#play-pause-button, .play-pause-button')?.click(); } })()"
        )
    }

    private func sendYouTubeJSClick(_ javascript: String) {
        let running = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        for browser in Self.browsers where running.contains(browser.bundle) {
            if backoff.isDenied(browser.source) { continue }
            if executeYouTubeJS(browser, javascript) != nil {
                return
            }
        }
    }

    private func sendLike() {
        guard latest?.source == .youtubeMusic else { return }
        if ytmBridge?.connected == true {
            ytmBridge?.send(YtmBridgeCommand(action: "like"))
        }
    }

    private func sendPlayQueue(_ index: Int) {
        guard latest?.source == .youtubeMusic else { return }
        if ytmBridge?.connected == true {
            ytmBridge?.send(YtmBridgeCommand(action: "playQueue", index: index))
        }
    }

    private func bringSourceForward() {
        guard let latest else { return }
        switch latest.source {
        case .spotify:
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client")
                .first?
                .activate()
        case .youtubeMusic:
            focusYouTubeTab()
        }
    }

    private func focusYouTubeTab() {
        let running = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        for browser in Self.browsers where running.contains(browser.bundle) {
            if backoff.isDenied(browser.source) { continue }
            let script = """
            tell application id "\(browser.bundle)"
              activate
            end tell
            """
            if browser.bundle == "com.apple.Safari" {
                _ = runScript(source: browser.source, """
                tell application "Safari"
                  activate
                  repeat with w in windows
                    repeat with t in tabs of w
                      if URL of t contains "music.youtube.com" then
                        set current tab of w to t
                        set index of w to 1
                        return "ok"
                      end if
                    end repeat
                  end repeat
                end tell
                """)
                return
            }
            _ = runScript(source: browser.source, script)
            _ = runScript(source: browser.source, browser.tabScript)
            return
        }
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
              set trackVolume to sound volume
              set trackShuffle to shuffling
              set trackRepeat to repeating
              set trackArt to artwork url of current track
              return playerState & "|" & trackName & "|" & trackArtist & "|" & trackDuration & "|" & trackPosition & "|" & trackVolume & "|" & trackShuffle & "|" & trackRepeat & "|" & trackArt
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
            case .pause:
                js = "(function(){ const v=document.querySelector('video'); if(v && !v.paused){ document.querySelector('#play-pause-button, .play-pause-button, ytmusic-player-bar #play-pause-button')?.click(); } })()"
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
              const img = bar.querySelector('.image img, img.image, yt-img-shadow img, .thumbnail img, img');
              const thumb = (img && (img.currentSrc || img.src)) || '';
              return title + '\\t' + artist + '\\t' + time + '\\t' + playing + '\\t' + thumb;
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
                let artwork = bits.count > 4 ? ytmHighResThumbnail(bits[4]) : ""
                return ExternalTrack(
                    source: .youtubeMusic,
                    title: bits[0],
                    artist: artist.isEmpty ? parsed.artist : artist,
                    durationSecs: duration,
                    positionSecs: position,
                    playing: playing,
                    artworkURL: artwork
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
