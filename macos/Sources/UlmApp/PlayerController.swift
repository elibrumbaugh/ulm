import AppKit
import Foundation
import UlmCore
import UniformTypeIdentifiers

let audioExtensions: Set<String> = Set(CompactFileTypes.audio)
let playlistExtensions: Set<String> = Set(CompactFileTypes.playlist)
let skinExtensions: Set<String> = Set(CompactFileTypes.skin)

/// Built-in Ulm Studio appearance, plus a user-supplied skin.
enum StudioAppearance: String, CaseIterable {
    case bone
    case charcoal
    case auto
    case custom
}

enum CompanionPlaylistPane: String {
    case list
    case queue
}

enum VisualizerMode: Int {
    case spectrum = 0
    case oscilloscope = 1
    case vu = 2

    mutating func cycle() {
        self = VisualizerMode(rawValue: (rawValue + 1) % 3) ?? .spectrum
    }
}

/// Owns the engine, skin, and compact window state.
final class PlayerController {
    let engine: UlmEngineHandle
    var palette: SkinPalette
    var skinPath: String
    var appearance: StudioAppearance = .bone
    var scale: IntegerScale {
        didSet {
            guard persistScale else { return }
            UlmPreferences.store.set(scale.factor, forKey: UlmPreferences.scaleKey)
        }
    }
    private var persistScale = false
    var visMode: VisualizerMode = .spectrum
    var visOscilloscope: Bool {
        get { visMode == .oscilloscope }
        set { visMode = newValue ? .oscilloscope : .spectrum }
    }
    var showRemaining = false
    var eqVisible = true
    var playlistVisible = true
    var autoHideEqInCompanion: Bool
    var eqHiddenByCompanion = false
    var preferredSource: PreferredCompanionSource
    var globalHotkeysEnabled: Bool
    var menuBarEnabled: Bool
    var menuBarTitleEnabled: Bool
    var menuBarTitleStyle: MenuBarTitleStyle
    var onEqAutoHide: ((Bool) -> Void)?
    var mainShaded = false
    var eqShaded = false
    var playlistShaded = false
    var playlistHeight: Double = CompactMetrics.height
    var selectedPlaylistIndex: Int = 0
    var playlistScroll: Int = 0
    var companionPlaylistPane: CompanionPlaylistPane = .list
    var lastAutoScrollTrack: String = ""
    var lastManualPlaylistScrollAt: TimeInterval?
    var lastCompanionListIdentity: String = ""
    var lastError: String?
    var onSkinLoadFailed: ((String) -> Void)?
    var snapshotLocked = false
    var onChange: (() -> Void)?
    var followExternal: Bool
    var companion: ExternalTrack?
    var companionNote: String?
    var companionMonitor: ExternalNowPlayingMonitor?
    var liveVisualizerEnabled: Bool
    var alwaysOnTop: Bool
    let companionTap = CompanionAudioTap()
    let spotifySession = SpotifySession()
    let ytmBridge = YtmBridgeServer()
    private var spotifyPolling = false
    var draggingSeek = false
    var draggingVolume = false
    var dragSeekValue: Double?
    var dragVolumeValue: Double?
    var pendingSeek: Double?
    var pendingVolume: Double?
    var pendingSeekAt: TimeInterval?
    var pendingVolumeAt: TimeInterval?
    var lastSeekSentAt: TimeInterval?
    var lastVolumeSentAt: TimeInterval?
    var mini = MiniPlayerState.default
    let albumArt = AlbumArtStore()
    var miniArtImage: NSImage?

    init(headless: Bool = false, snapshot: Bool = false) {
        engine = UlmEngineHandle(headless: headless)
        skinPath = defaultStudioSkinPath()
        palette = SkinPalette.load(path: skinPath) ?? .studioFallback
        engine.volume = 0.8
        engine.eqEnabled = true
        snapshotLocked = snapshot
        let defaults = UlmPreferences.store
        if snapshot {
            scale = IntegerScale.launchDefault
            followExternal = true
            liveVisualizerEnabled = true
            alwaysOnTop = false
            autoHideEqInCompanion = false
            preferredSource = .auto
            globalHotkeysEnabled = false
            menuBarEnabled = true
            menuBarTitleEnabled = true
            menuBarTitleStyle = .artistTitle
        } else {
            let storedScale = defaults.object(forKey: UlmPreferences.scaleKey) as? Double
            let visibleWidth = Double(NSScreen.main?.visibleFrame.width ?? 0)
            let resolved = IntegerScale.resolveLaunchScale(
                storedFactor: storedScale,
                visibleWidth: visibleWidth
            )
            scale = resolved.scale
            persistScale = true
            if resolved.persist {
                defaults.set(resolved.scale.factor, forKey: UlmPreferences.scaleKey)
            }
            if defaults.object(forKey: UlmPreferences.followExternalKey) == nil {
                followExternal = true
            } else {
                followExternal = defaults.bool(forKey: UlmPreferences.followExternalKey)
            }
            if defaults.object(forKey: UlmPreferences.liveVisualizerKey) == nil {
                liveVisualizerEnabled = true
            } else {
                liveVisualizerEnabled = defaults.bool(forKey: UlmPreferences.liveVisualizerKey)
            }
            alwaysOnTop = defaults.bool(forKey: UlmPreferences.alwaysOnTopKey)
            autoHideEqInCompanion = defaults.bool(forKey: UlmPreferences.autoHideEqKey)
            if let raw = defaults.string(forKey: UlmPreferences.preferredSourceKey),
               let stored = PreferredCompanionSource(rawValue: raw) {
                preferredSource = stored
            } else {
                preferredSource = .auto
            }
            if defaults.object(forKey: UlmPreferences.globalHotkeysKey) == nil {
                globalHotkeysEnabled = true
            } else {
                globalHotkeysEnabled = defaults.bool(forKey: UlmPreferences.globalHotkeysKey)
            }
            menuBarEnabled = defaults.bool(forKey: UlmPreferences.menuBarKey)
            menuBarTitleEnabled = defaults.bool(forKey: UlmPreferences.menuBarTitleKey)
            if let raw = defaults.string(forKey: UlmPreferences.menuBarTitleStyleKey),
               let stored = MenuBarTitleStyle(rawValue: raw) {
                menuBarTitleStyle = stored
            } else {
                menuBarTitleStyle = .title
            }
            ytmBridge.start()
            mini = Self.loadMiniState()
        }
        albumArt.onUpdate = { [weak self] in
            self?.refreshMiniArt()
            self?.onChange?()
        }
    }

    static func loadMiniState() -> MiniPlayerState {
        var values: [String: Any] = [:]
        let defaults = UserDefaults.standard
        if defaults.object(forKey: MiniDefaultsKey.active) != nil {
            values[MiniDefaultsKey.active] = defaults.bool(forKey: MiniDefaultsKey.active)
        }
        if let layout = defaults.string(forKey: MiniDefaultsKey.layout) {
            values[MiniDefaultsKey.layout] = layout
        }
        if let size = defaults.string(forKey: MiniDefaultsKey.size) {
            values[MiniDefaultsKey.size] = size
        }
        if defaults.object(forKey: MiniDefaultsKey.originX) != nil {
            values[MiniDefaultsKey.originX] = defaults.double(forKey: MiniDefaultsKey.originX)
        }
        if defaults.object(forKey: MiniDefaultsKey.originY) != nil {
            values[MiniDefaultsKey.originY] = defaults.double(forKey: MiniDefaultsKey.originY)
        }
        if defaults.object(forKey: MiniDefaultsKey.alwaysOnTop) != nil {
            values[MiniDefaultsKey.alwaysOnTop] = defaults.bool(forKey: MiniDefaultsKey.alwaysOnTop)
        }
        if defaults.object(forKey: MiniDefaultsKey.allSpaces) != nil {
            values[MiniDefaultsKey.allSpaces] = defaults.bool(forKey: MiniDefaultsKey.allSpaces)
        }
        return miniDecodeDefaults(values)
    }

    func persistMini() {
        guard !snapshotLocked else { return }
        let encoded = miniEncodeDefaults(mini)
        let defaults = UserDefaults.standard
        defaults.set(mini.active, forKey: MiniDefaultsKey.active)
        defaults.set(mini.layout.rawValue, forKey: MiniDefaultsKey.layout)
        defaults.set(mini.size.rawValue, forKey: MiniDefaultsKey.size)
        defaults.set(mini.alwaysOnTop, forKey: MiniDefaultsKey.alwaysOnTop)
        defaults.set(mini.allSpaces, forKey: MiniDefaultsKey.allSpaces)
        if let x = encoded[MiniDefaultsKey.originX] as? Double {
            defaults.set(x, forKey: MiniDefaultsKey.originX)
        }
        if let y = encoded[MiniDefaultsKey.originY] as? Double {
            defaults.set(y, forKey: MiniDefaultsKey.originY)
        }
    }

    func currentLocalPath() -> String {
        let index = engine.playlistCurrent
        guard index >= 0 else { return "" }
        return engine.playlistPath(index)
    }

    func refreshMiniArt() {
        let backing = Double(NSScreen.main?.backingScaleFactor ?? 2)
        let needed = miniArtPixelSide(layout: mini.layout, size: mini.size, backingScale: backing)
        let request = miniArtRequest(
            showingCompanion: showingCompanion,
            companion: companion,
            spotifyImages: spotifySession.playbackContext.albumImages,
            neededSide: needed,
            localPath: currentLocalPath()
        )
        if request.key == "none" {
            miniArtImage = nil
            return
        }
        if let cached = albumArt.image(for: request.key) {
            miniArtImage = cached
            return
        }
        miniArtImage = albumArt.image(for: request.key)
        if !request.remoteURL.isEmpty {
            albumArt.requestRemote(urlString: request.remoteURL, key: request.key)
        } else if !request.localPath.isEmpty {
            albumArt.requestLocal(path: request.localPath, key: request.key)
        }
    }

    var showingCompanion: Bool {
        companionOwner(
            localState: engine.state,
            followEnabled: followExternal,
            external: companion,
            preferred: preferredSource
        ) == .external
    }

    var sourcePillLabel: String {
        if showingCompanion, let companion {
            return companion.source == .youtubeMusic ? "YTM" : "SPOTIFY"
        }
        return "LOCAL"
    }

    var jumpUsesSpotify: Bool {
        showingCompanion && companion?.source == .spotify && spotifySession.canSearchAndLibrary
    }

    var currentLiked: Bool {
        if showingCompanion, companion?.source == .spotify {
            return spotifySession.currentTrackSaved
        }
        if showingCompanion, companion?.source == .youtubeMusic {
            return companion?.liked ?? ytmBridge.state.liked
        }
        return false
    }

    var likeEnabled: Bool {
        if showingCompanion, companion?.source == .spotify {
            return spotifySession.canSearchAndLibrary
        }
        if showingCompanion, companion?.source == .youtubeMusic {
            return ytmBridge.connected
        }
        return false
    }

    var youtubeJavaScriptAvailable: Bool {
        showingCompanion && companion?.source == .youtubeMusic
    }

    var spotifyAppleScriptAvailable: Bool {
        showingCompanion && companion?.source == .spotify
    }

    var controlMatrix: CompanionControlMatrix {
        companionControlMatrix(
            showingCompanion: showingCompanion,
            source: companion?.source,
            spotifyWebAPIReady: spotifySession.webAPIPlaybackReady,
            spotifyAppleScriptAvailable: spotifyAppleScriptAvailable,
            youtubeBridgeConnected: ytmBridge.connected,
            youtubeJavaScriptAvailable: youtubeJavaScriptAvailable,
            likeEnabled: likeEnabled,
            seekEnabled: companionSeekEnabled,
            volumeEnabled: companionVolumeEnabled
        )
    }

    var displayShuffle: Bool {
        if showingCompanion, companion?.source == .spotify {
            if spotifySession.webAPIPlaybackReady { return spotifySession.shuffle }
            return companion?.shuffle ?? false
        }
        if showingCompanion, companion?.source == .youtubeMusic {
            if ytmBridge.connected { return ytmBridge.state.shuffle }
            return companion?.shuffle ?? false
        }
        return engine.shuffle
    }

    var displayRepeatMode: RepeatCycle {
        if showingCompanion, companion?.source == .spotify {
            if spotifySession.webAPIPlaybackReady { return spotifySession.repeatMode.cycle }
            return companion?.repeatMode?.cycle ?? .off
        }
        if showingCompanion, companion?.source == .youtubeMusic {
            if ytmBridge.connected { return ytmBridge.state.repeatMode.cycle }
            return companion?.repeatMode?.cycle ?? .off
        }
        return engine.repeatMode
    }

    var displayTitle: String {
        if showingCompanion, let companion {
            return companion.title
        }
        return model.currentTitle
    }

    var displayArtist: String {
        if showingCompanion, let companion {
            return companion.artist
        }
        return engine.artist
    }

    /// True when a local or companion track is current, including pause.
    var menuBarHasTrack: Bool {
        if showingCompanion {
            guard let companion else { return false }
            let title = companion.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let artist = companion.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            return !title.isEmpty || !artist.isEmpty
        }
        return engine.state == .playing || engine.state == .paused
    }

    var menuBarIsPlaying: Bool {
        if showingCompanion {
            return companion?.playing ?? false
        }
        return engine.state == .playing
    }

    var menuBarIsPaused: Bool {
        menuBarHasTrack && !menuBarIsPlaying
    }

    var menuBarSourceLabel: String {
        if showingCompanion, let companion {
            return companion.source == .youtubeMusic ? "YouTube Music" : "Spotify"
        }
        return "Local"
    }

    var displayPosition: Double? {
        if showingCompanion {
            settlePendingCompanionControls()
            return companionDisplayedValue(
                live: companion?.positionSecs,
                pending: pendingSeek,
                dragging: draggingSeek,
                dragValue: dragSeekValue
            )
        }
        return engine.positionSecs
    }

    var displayVolume: Double {
        if showingCompanion {
            settlePendingCompanionControls()
            return companionDisplayedValue(
                live: companion?.volume,
                pending: pendingVolume,
                dragging: draggingVolume,
                dragValue: dragVolumeValue
            ) ?? Double(engine.volume)
        }
        return Double(engine.volume)
    }

    var companionSeekRouteNow: CompanionControlRoute {
        companionSeekRoute(
            showingCompanion: showingCompanion,
            source: companion?.source,
            spotifyWebAPIReady: spotifySession.webAPIPlaybackReady,
            youtubeBridgeConnected: ytmBridge.connected
        )
    }

    var companionVolumeRouteNow: CompanionControlRoute {
        companionVolumeRoute(
            showingCompanion: showingCompanion,
            source: companion?.source,
            spotifyWebAPIReady: spotifySession.webAPIPlaybackReady,
            youtubeBridgeConnected: ytmBridge.connected
        )
    }

    var companionSeekEnabled: Bool {
        !showingCompanion || companionControlEnabled(companionSeekRouteNow)
    }

    var companionVolumeEnabled: Bool {
        !showingCompanion || companionControlEnabled(companionVolumeRouteNow)
    }

    var displayDuration: Double? {
        if showingCompanion {
            return companion?.durationSecs
        }
        let duration = engine.durationSecs
        return duration > 0 ? duration : nil
    }

    var displaySourceLine: String {
        if showingCompanion, let companion {
            return companion.sourceLine
        }
        return localMetadataLine()
    }

    func setFollowExternal(_ enabled: Bool) {
        followExternal = enabled
        if !snapshotLocked {
            UlmPreferences.store.set(enabled, forKey: UlmPreferences.followExternalKey)
        }
        if enabled {
            companionMonitor?.start()
        } else {
            companion = nil
            companionMonitor?.stop()
        }
        if !enabled {
            companionTap.stop()
            spotifySession.stopPolling()
        }
        refresh()
    }

    func setAlwaysOnTop(_ enabled: Bool) {
        alwaysOnTop = enabled
        if !snapshotLocked {
            UlmPreferences.store.set(enabled, forKey: UlmPreferences.alwaysOnTopKey)
        }
        refresh()
    }

    func toggleAlwaysOnTop() {
        setAlwaysOnTop(!alwaysOnTop)
    }

    func setLiveVisualizer(_ enabled: Bool) {
        liveVisualizerEnabled = enabled
        if !snapshotLocked {
            UlmPreferences.store.set(enabled, forKey: UlmPreferences.liveVisualizerKey)
        }
        if enabled {
            companionTap.resetFailure()
        }
        syncCompanionCapture()
        refresh()
    }

    func syncCompanionCapture() {
        if showingCompanion, liveVisualizerEnabled {
            companionTap.start()
        } else {
            companionTap.stop()
        }
        if showingCompanion, companion?.source == .spotify, spotifySession.connected {
            if !spotifyPolling {
                spotifySession.startPolling()
                spotifyPolling = true
            }
            spotifySession.refreshIfTrackChanged(companion)
        } else if spotifyPolling {
            spotifySession.stopPolling()
            spotifyPolling = false
        }
        companionMonitor?.preferred = preferredSource
        applyEqCompanionPolicy()
    }

    func applyEqCompanionPolicy() {
        let owner = companionOwner(
            localState: engine.state,
            followEnabled: followExternal,
            external: companion,
            preferred: preferredSource
        )
        if shouldAutoHideEq(
            showingCompanion: owner == .external,
            autoHideEnabled: autoHideEqInCompanion,
            eqVisible: eqVisible
        ) {
            eqHiddenByCompanion = true
            onEqAutoHide?(true)
        } else if shouldRestoreEq(
            showingCompanion: owner == .external,
            autoHideEnabled: autoHideEqInCompanion,
            hiddenByCompanion: eqHiddenByCompanion
        ) {
            eqHiddenByCompanion = false
            onEqAutoHide?(false)
        }
    }

    func setAutoHideEqInCompanion(_ enabled: Bool) {
        autoHideEqInCompanion = enabled
        if !snapshotLocked {
            UlmPreferences.store.set(enabled, forKey: UlmPreferences.autoHideEqKey)
        }
        applyEqCompanionPolicy()
        refresh()
    }

    func cycleSource() {
        let next = nextPreferredSource(
            current: preferredSource == .auto ? (showingCompanion ? (companion?.source == .youtubeMusic ? .youtubeMusic : .spotify) : .local) : preferredSource,
            spotifyAvailable: companionMonitor?.spotifyAvailable ?? (companion?.source == .spotify),
            youtubeAvailable: companionMonitor?.youtubeAvailable ?? (companion?.source == .youtubeMusic) || ytmBridge.connected
        )
        preferredSource = next
        if !snapshotLocked {
            UlmPreferences.store.set(next.rawValue, forKey: UlmPreferences.preferredSourceKey)
        }
        companionMonitor?.preferred = next
        refresh()
    }

    func focusActiveSource() {
        if showingCompanion {
            companionMonitor?.focusActiveSource()
        }
    }

    func toggleLike() {
        if showingCompanion, companion?.source == .spotify {
            spotifySession.toggleSaved()
        } else if showingCompanion, companion?.source == .youtubeMusic {
            companionMonitor?.toggleLike()
        }
        refresh()
    }

    func playCompanionQueue(index: Int) {
        if companion?.source == .spotify {
            if companionPlaylistPane == .list {
                let rows = companionListRows
                guard rows.indices.contains(index) else { return }
                if showingSpotifyListQueueFallback {
                    spotifySession.playQueueItem(at: index)
                } else {
                    spotifySession.playListItem(at: index)
                }
            } else {
                let rows = spotifyQueueRows
                guard rows.indices.contains(index) else { return }
                if index == 0 { return }
                spotifySession.playQueueItem(at: index)
            }
        } else if companion?.source == .youtubeMusic {
            companionMonitor?.playQueueIndex(index)
        }
        refresh()
    }

    func setGlobalHotkeys(_ enabled: Bool) {
        globalHotkeysEnabled = enabled
        if !snapshotLocked {
            UlmPreferences.store.set(enabled, forKey: UlmPreferences.globalHotkeysKey)
        }
        refresh()
    }

    func setMenuBar(_ enabled: Bool) {
        menuBarEnabled = enabled
        if !snapshotLocked {
            UlmPreferences.store.set(enabled, forKey: UlmPreferences.menuBarKey)
        }
        refresh()
    }

    func setMenuBarTitle(_ enabled: Bool) {
        menuBarTitleEnabled = enabled
        if !snapshotLocked {
            UlmPreferences.store.set(enabled, forKey: UlmPreferences.menuBarTitleKey)
        }
        refresh()
    }

    func setMenuBarTitleStyle(_ style: MenuBarTitleStyle) {
        menuBarTitleStyle = style
        if !snapshotLocked {
            UlmPreferences.store.set(style.rawValue, forKey: UlmPreferences.menuBarTitleStyleKey)
        }
        refresh()
    }

    func visualizerSpectrum(bands: Int) -> [Float] {
        visualizerBars(
            local: engine.spectrum(bands: bands),
            companion: companionTap.analyzer.spectrum(bands: bands),
            useCompanion: showingCompanion && companionTap.active,
            bands: bands
        )
    }

    func visualizerOscilloscope(count: Int) -> [Float] {
        if showingCompanion && companionTap.active {
            return companionTap.analyzer.oscilloscope(count: count)
        }
        return engine.oscilloscope(count: count)
    }

    func visualizerVu() -> VuMeterReading {
        if showingCompanion && companionTap.active {
            return VuMeterReading(levels: companionTap.analyzer.vuLevels())
        }
        return VuMeterReading(levels: engine.vuLevels())
    }

    var showingSpotifyQueue: Bool {
        showingCompanion && companion?.source == .spotify && spotifySession.connected
            && !spotifySession.queue.rows.isEmpty
    }

    var showingYouTubeQueue: Bool {
        showingCompanion && companion?.source == .youtubeMusic && ytmBridge.connected
            && !ytmBridge.state.queue.isEmpty
    }

    var showingCompanionQueue: Bool {
        showingSpotifyQueue || showingYouTubeQueue
    }

    var showingSpotifyListPane: Bool {
        showingCompanion && companion?.source == .spotify && spotifySession.connected
            && companionPlaylistPane == .list
    }

    var showingSpotifyContextList: Bool {
        showingSpotifyListPane && spotifySession.contextList.hasList
    }

    var showingYouTubeListPane: Bool {
        showingCompanion && companion?.source == .youtubeMusic && ytmBridge.connected
            && companionPlaylistPane == .list
    }

    var showingYouTubeFullList: Bool {
        showingYouTubeListPane && !ytmBridge.state.queue.isEmpty && !ytmBridge.state.listUnavailable
    }

    var showingYouTubeListUnavailable: Bool {
        showingYouTubeListPane && (ytmBridge.state.listUnavailable || ytmBridge.state.queue.isEmpty)
    }

    var showingCompanionList: Bool {
        showingSpotifyListPane || showingYouTubeListPane
    }

    var showingCompanionPlaylistChrome: Bool {
        showingCompanionList || showingCompanionQueue
            || (showingCompanion && companion?.source == .spotify && spotifySession.connected)
            || (showingCompanion && companion?.source == .youtubeMusic && ytmBridge.connected)
    }

    var companionPlaylistTitle: String {
        if showingSpotifyListPane {
            let name = spotifySession.contextList.name
            return name.isEmpty ? "SPOTIFY" : name.uppercased()
        }
        if showingYouTubeListPane {
            let name = sanitizedCompanionListTitle(ytmBridge.state.playlistTitle, fallback: "")
            if !name.isEmpty { return name.uppercased() }
            let album = sanitizedCompanionListTitle(companion?.album ?? "", fallback: "")
            return album.isEmpty ? "YTM LIST" : album.uppercased()
        }
        if showingYouTubeQueue { return "YTM QUEUE" }
        if showingSpotifyQueue { return "SPOTIFY QUEUE" }
        return "PLAYLIST"
    }

    var companionPlaylistNote: String? {
        if showingCompanion, companion?.source == .spotify, companionPlaylistPane == .list {
            return spotifySession.contextList.unavailableNote
        }
        if showingYouTubeListUnavailable {
            return ytmListUnavailableNote
        }
        return nil
    }

    var showingSpotifyListQueueFallback: Bool {
        showingSpotifyListPane
            && !spotifySession.contextList.hasList
            && spotifySession.contextList.unavailableNote != nil
    }

    var companionListRows: [SpotifyQueueItem] {
        if showingSpotifyListQueueFallback {
            return spotifyQueueRows
        }
        if showingSpotifyListPane {
            return spotifySession.contextList.items
        }
        if showingYouTubeFullList {
            return youtubeQueueRows.map {
                SpotifyQueueItem(title: $0.title, artist: $0.artist, durationSecs: $0.durationSecs, uri: $0.videoId)
            }
        }
        return []
    }

    var companionListCurrentIndex: Int? {
        if showingSpotifyListQueueFallback {
            return spotifyQueueRows.isEmpty ? nil : 0
        }
        if showingSpotifyListPane {
            return spotifySession.contextList.currentIndex
        }
        if showingYouTubeFullList {
            return ytmBridge.state.currentIndex
        }
        return nil
    }

    func toggleCompanionPlaylistPane() {
        companionPlaylistPane = companionPlaylistPane == .list ? .queue : .list
        playlistScroll = 0
        refresh()
    }

    func scrollCompanionPlaylist(by delta: Int, visible: Int, count: Int) {
        let maxScroll = max(count - visible, 0)
        playlistScroll = min(max(playlistScroll + delta, 0), maxScroll)
        lastManualPlaylistScrollAt = Date().timeIntervalSince1970
        if showingSpotifyContextList {
            spotifySession.loadMoreContextIfNeeded(visibleEnd: playlistScroll + visible)
        }
        refresh()
    }

    func noteCompanionListIdentityIfNeeded() {
        let identity: String
        if companion?.source == .spotify {
            identity = "spotify|\(spotifySession.contextList.contextURI)|\(spotifySession.playbackContext.currentURI)"
        } else if companion?.source == .youtubeMusic {
            identity = "ytm|\(ytmListIdentity(ytmBridge.state))|\(ytmBridge.state.currentIndex ?? -1)"
        } else {
            identity = ""
        }
        guard identity != lastCompanionListIdentity else { return }
        let previous = lastCompanionListIdentity
        lastCompanionListIdentity = identity
        guard !previous.isEmpty else { return }
        lastAutoScrollTrack = ""
        playlistScroll = min(playlistScroll, max(companionListRows.count - 1, 0))
    }

    func autoScrollCompanionPlaylistIfNeeded(visible: Int) {
        noteCompanionListIdentityIfNeeded()
        guard showingCompanionList, let current = companionListCurrentIndex else { return }
        let contextKey: String
        if companion?.source == .spotify {
            contextKey = spotifySession.contextList.contextURI
        } else {
            contextKey = ytmBridge.state.playlistTitle
        }
        let key = "\(contextKey)|\(companion?.title ?? "")|\(current)|\(companionPlaylistPane.rawValue)"
        guard key != lastAutoScrollTrack else { return }
        guard companionShouldAutoScrollNowPlaying(
            now: Date().timeIntervalSince1970,
            lastManualScrollAt: lastManualPlaylistScrollAt
        ) else { return }
        lastAutoScrollTrack = key
        if current < playlistScroll {
            playlistScroll = current
        } else if current >= playlistScroll + visible {
            playlistScroll = max(current - visible + 1, 0)
        }
        if showingSpotifyContextList {
            spotifySession.loadMoreContextIfNeeded(visibleEnd: playlistScroll + visible)
        }
    }

    var spotifyQueueRows: [SpotifyQueueItem] {
        spotifySession.queue.rows
    }

    var youtubeQueueRows: [YtmQueueItem] {
        ytmBridge.state.queue
    }

    var playlistHint: String {
        if showingCompanion, companion?.source == .spotify, !spotifySession.connected {
            return "Connect Spotify Queue in Settings"
        }
        if showingCompanion, companion?.source == .spotify, spotifySession.statusNote == "Reconnect Spotify" {
            return "Reconnect Spotify"
        }
        if showingCompanion, companion?.source == .youtubeMusic, !ytmBridge.connected {
            return "Load the YouTube Music Bridge in Settings"
        }
        return "Drop files or press Open"
    }

    var ytmBridgeNote: String {
        ytmBridge.statusNote
    }

    var liveVisualizerNote: String {
        if !liveVisualizerEnabled {
            return "Live visualizer for Spotify & YouTube Music is off."
        }
        return companionTap.statusNote
    }

    var model: TransportModel {
        var model = engine.snapshotModel()
        if model.rows.indices.contains(selectedPlaylistIndex) {
            model.selectedIndex = selectedPlaylistIndex
        }
        return model
    }

    func refresh() {
        onChange?()
    }

    func loadSkin(path: String) -> Bool {
        guard let loaded = SkinPalette.load(path: path) else {
            lastError = "Could not load skin"
            restoreDefaultSkinAfterFailure()
            onSkinLoadFailed?(lastError ?? "Could not load skin")
            refresh()
            return false
        }
        palette = loaded
        skinPath = path
        if path == studioSkinPath(dark: false) || path.hasSuffix("/ulm-studio") {
            appearance = .bone
        } else if path == studioSkinPath(dark: true) || path.hasSuffix("/ulm-studio-dark") {
            appearance = .charcoal
        } else {
            appearance = .custom
        }
        lastError = nil
        refresh()
        return true
    }

    func restoreDefaultSkinAfterFailure() {
        let dark = appearance == .charcoal
            || (appearance == .auto && NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        let path = studioSkinPath(dark: dark)
        if let loaded = SkinPalette.load(path: path) {
            palette = loaded
            skinPath = path
        } else {
            palette = .studioFallback
            skinPath = defaultStudioSkinPath()
        }
        if appearance == .custom {
            appearance = dark ? .charcoal : .bone
        }
    }

    func applyAppearance(_ mode: StudioAppearance) {
        appearance = mode
        switch mode {
        case .bone:
            _ = loadSkin(path: studioSkinPath(dark: false))
            appearance = .bone
        case .charcoal:
            _ = loadSkin(path: studioSkinPath(dark: true))
            appearance = .charcoal
        case .auto:
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            _ = loadSkin(path: studioSkinPath(dark: dark))
            appearance = .auto
        case .custom:
            break
        }
    }

    func applyAutoAppearanceIfNeeded() {
        guard appearance == .auto else { return }
        applyAppearance(.auto)
    }

    /// Settings chrome follows Bone, Charcoal, or the system when Auto is on.
    var settingsUsesDarkChrome: Bool {
        switch appearance {
        case .bone:
            return false
        case .charcoal:
            return true
        case .auto:
            return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        case .custom:
            guard let canvas = palette.canvas.usingColorSpace(.sRGB) else { return false }
            let luminance = 0.2126 * canvas.redComponent + 0.7152 * canvas.greenComponent + 0.0722 * canvas.blueComponent
            return luminance < 0.45
        }
    }

    func openPaths(_ urls: [URL], append: Bool) {
        var files: [URL] = []
        var skins: [URL] = []
        for url in urls {
            collect(url, files: &files, skins: &skins)
        }
        if let skin = skins.first {
            _ = loadSkin(path: skin.path)
        }
        guard !files.isEmpty else {
            refresh()
            return
        }
        if showingCompanion {
            preferredSource = .local
            if !snapshotLocked {
                UlmPreferences.store.set(PreferredCompanionSource.local.rawValue, forKey: UlmPreferences.preferredSourceKey)
            }
            companionMonitor?.preferred = .local
        }
        if append, engine.playlistLength > 0 {
            for file in files {
                _ = engine.playlistAdd(file.path)
            }
        } else if files.count == 1, playlistExtensions.contains(files[0].pathExtension.lowercased()) {
            _ = engine.loadPlaylist(files[0].path)
            _ = engine.play()
        } else {
            _ = engine.playlistClear()
            for file in files {
                _ = engine.playlistAdd(file.path)
            }
            _ = engine.play()
        }
        selectedPlaylistIndex = max(engine.playlistCurrent, 0)
        lastError = engine.lastError.isEmpty ? nil : engine.lastError
        refresh()
    }

    func toggleShuffle() {
        let matrix = controlMatrix
        guard matrix.shuffle.enabled else { return }
        if showingCompanion {
            if companion?.source == .spotify, spotifySession.webAPIPlaybackReady {
                spotifySession.setShuffle(!displayShuffle)
            } else {
                companionMonitor?.toggleShuffle()
            }
            refresh()
            return
        }
        engine.shuffle.toggle()
        refresh()
    }

    func cycleRepeat() {
        let matrix = controlMatrix
        guard matrix.repeat.enabled else { return }
        if showingCompanion {
            if companion?.source == .spotify, spotifySession.webAPIPlaybackReady {
                let next = CompanionRepeatMode.from(cycle: displayRepeatMode).cycled()
                spotifySession.setRepeat(next)
            } else {
                companionMonitor?.cycleRepeat()
            }
            refresh()
            return
        }
        _ = engine.cycleRepeat()
        refresh()
    }

    func stopPlayback() {
        if showingCompanion {
            if companion?.source == .spotify, spotifySession.webAPIPlaybackReady {
                spotifySession.pausePlayback()
                spotifySession.seek(seconds: 0)
                companion?.playing = false
                companion?.positionSecs = 0
            } else {
                companionMonitor?.stopPlayback()
            }
            refresh()
            return
        }
        _ = engine.stop()
        refresh()
    }

    func playPause() {
        if showingCompanion {
            companionMonitor?.playPause()
            refresh()
            return
        }
        if engine.state == .playing {
            _ = engine.pause()
        } else {
            _ = engine.play()
        }
        refresh()
    }

    func playLocalOrCompanion() {
        if showingCompanion {
            companionMonitor?.playPause()
        } else {
            _ = engine.play()
        }
        refresh()
    }

    func pauseLocalOrCompanion() {
        if showingCompanion {
            if companion?.playing == true {
                companionMonitor?.playPause()
            }
        } else {
            _ = engine.pause()
        }
        refresh()
    }

    func nextTrack() {
        if showingCompanion {
            companionMonitor?.next()
        } else {
            _ = engine.next()
        }
        refresh()
    }

    func previousTrack() {
        if showingCompanion {
            companionMonitor?.previous()
        } else {
            _ = engine.previous()
        }
        refresh()
    }

    func seek(by delta: Double) {
        if showingCompanion {
            let current = displayPosition ?? companion?.positionSecs ?? 0
            seekCompanion(to: max(0, current + delta), force: true)
            return
        }
        let next = max(0, engine.positionSecs + delta)
        _ = engine.seek(seconds: next)
        refresh()
    }

    func beginCompanionSeekDrag() {
        draggingSeek = true
        dragSeekValue = displayPosition ?? companion?.positionSecs ?? 0
    }

    func seekCompanion(to seconds: Double, force: Bool = false) {
        guard showingCompanion, companionSeekEnabled else { return }
        let target = max(0, seconds)
        dragSeekValue = target
        pendingSeek = target
        pendingSeekAt = Date().timeIntervalSince1970
        companion?.positionSecs = target
        let now = Date().timeIntervalSince1970
        if shouldSendCompanionControl(now: now, lastSent: lastSeekSentAt, force: force || !draggingSeek) {
            lastSeekSentAt = now
            sendCompanionSeek(target)
        }
        refresh()
    }

    func endCompanionSeekDrag() {
        if let dragSeekValue {
            seekCompanion(to: dragSeekValue, force: true)
        }
        draggingSeek = false
        dragSeekValue = nil
    }

    func beginCompanionVolumeDrag() {
        draggingVolume = true
        dragVolumeValue = displayVolume
    }

    func setCompanionVolume(_ value: Double, force: Bool = false) {
        guard showingCompanion, companionVolumeEnabled else { return }
        let target = min(max(value, 0), 1)
        dragVolumeValue = target
        pendingVolume = target
        pendingVolumeAt = Date().timeIntervalSince1970
        companion?.volume = target
        let now = Date().timeIntervalSince1970
        if shouldSendCompanionControl(now: now, lastSent: lastVolumeSentAt, force: force || !draggingVolume) {
            lastVolumeSentAt = now
            sendCompanionVolume(target)
        }
        refresh()
    }

    func endCompanionVolumeDrag() {
        if let dragVolumeValue {
            setCompanionVolume(dragVolumeValue, force: true)
        }
        draggingVolume = false
        dragVolumeValue = nil
    }

    private func sendCompanionSeek(_ seconds: Double) {
        switch companionSeekRouteNow {
        case .spotifyWebAPI:
            spotifySession.seek(seconds: seconds)
        case .spotifyAppleScript, .youtubeBridge:
            companionMonitor?.seek(seconds: seconds)
        case .local, .unavailable:
            break
        }
    }

    private func sendCompanionVolume(_ value: Double) {
        switch companionVolumeRouteNow {
        case .spotifyWebAPI:
            spotifySession.setVolume(fraction: value)
        case .spotifyAppleScript, .youtubeBridge:
            companionMonitor?.setVolume(value)
        case .local, .unavailable:
            break
        }
    }

    private func settlePendingCompanionControls() {
        let now = Date().timeIntervalSince1970
        if companionPendingSettled(
            live: companion?.positionSecs,
            pending: pendingSeek,
            elapsed: pendingSeekAt.map { now - $0 } ?? 0,
            tolerance: 1.25
        ) {
            pendingSeek = nil
            pendingSeekAt = nil
        }
        if companionPendingSettled(
            live: companion?.volume,
            pending: pendingVolume,
            elapsed: pendingVolumeAt.map { now - $0 } ?? 0,
            tolerance: 0.03
        ) {
            pendingVolume = nil
            pendingVolumeAt = nil
        }
    }

    func localMetadataLine() -> String {
        let path = engine.path
        let ext = URL(fileURLWithPath: path).pathExtension.uppercased()
        let channels = engine.trackChannels
        let rate = engine.trackSampleRate
        if path.isEmpty { return "LOCAL · LOSSLESS" }
        let codec = ext.isEmpty ? "AUDIO" : ext
        let khz = rate > 0 ? String(format: "%.1f kHz", Double(rate) / 1000) : "— kHz"
        let ch = channels == 1 ? "MONO" : "STEREO"
        return "\(codec) · \(khz) · \(ch)"
    }

    func nudgeVolume(_ delta: Float) {
        if showingCompanion {
            setCompanionVolume(displayVolume + Double(delta), force: true)
            return
        }
        engine.volume = min(max(engine.volume + delta, 0), 1)
        refresh()
    }

    func toggleScale() {
        scale.toggle()
        refresh()
    }

    private func collect(_ url: URL, files: inout [URL], skins: inout [URL]) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("skin.toml").path) {
                skins.append(url)
                return
            }
            let items = (try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil
            )) ?? []
            for item in items.sorted(by: { $0.path < $1.path }) {
                collect(item, files: &files, skins: &skins)
            }
            return
        }
        let ext = url.pathExtension.lowercased()
        if skinExtensions.contains(ext) {
            skins.append(url)
        } else if audioExtensions.contains(ext) || playlistExtensions.contains(ext) {
            files.append(url)
        }
    }
}

/// Presents `NSOpenPanel` on the main actor after the current mouse or menu event.
/// Compact player windows are `NSPanel`s, so the open panel is shown with `begin`
/// once click tracking has finished and the compact windows are restored afterward.
@MainActor
enum FilePanelPresenter {
    private static var activePanel: NSOpenPanel?
    private static var restoreWindow: NSWindow?

    static func presentOpen(append: Bool, controller: PlayerController, restore window: NSWindow?) {
        present(kind: append ? .add : .open, restore: window, alwaysOnTop: controller.alwaysOnTop) { urls in
            controller.openPaths(urls, append: append)
        }
    }

    static func presentSkin(controller: PlayerController, restore window: NSWindow?) {
        present(kind: .skin, restore: window, alwaysOnTop: controller.alwaysOnTop) { urls in
            guard let url = urls.first else { return }
            _ = controller.loadSkin(path: url.path)
        }
    }

    static func contentTypes(for configuration: FilePanelConfiguration) -> [UTType] {
        var types: [UTType] = []
        var seen: Set<String> = []
        if configuration.includeFolders {
            types.append(.folder)
            seen.insert(UTType.folder.identifier)
        }
        for ext in configuration.filenameExtensions {
            guard let type = UTType(filenameExtension: ext) else { continue }
            if seen.insert(type.identifier).inserted {
                types.append(type)
            }
        }
        return types
    }

    private static func present(
        kind: FilePanelKind,
        restore window: NSWindow?,
        alwaysOnTop: Bool,
        handler: @escaping ([URL]) -> Void
    ) {
        restoreWindow = window
        // `presentOpenPanel` already hops to the next main-queue turn so the
        // out-of-process panel starts after click tracking finishes.
        show(kind: kind, alwaysOnTop: alwaysOnTop, handler: handler)
    }

    private static func show(
        kind: FilePanelKind,
        alwaysOnTop: Bool,
        handler: @escaping ([URL]) -> Void
    ) {
        if activePanel != nil { return }
        NSApp.activate(ignoringOtherApps: true)

        let configuration = filePanelConfiguration(for: kind)
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = configuration.allowsMultipleSelection
        panel.canChooseDirectories = configuration.canChooseDirectories
        panel.canChooseFiles = configuration.canChooseFiles
        panel.canCreateDirectories = false
        panel.message = configuration.message
        panel.prompt = configuration.prompt
        panel.treatsFilePackagesAsDirectories = true
        panel.level = alwaysOnTop ? .modalPanel : .normal
        let types = contentTypes(for: configuration)
        if !types.isEmpty {
            panel.allowedContentTypes = types
        }
        activePanel = panel
        panel.begin { response in
            activePanel = nil
            if response == .OK {
                handler(panel.urls)
            }
            restoreCompactWindows()
        }
    }

    private static func restoreCompactWindows() {
        NSApp.activate(ignoringOtherApps: true)
        restoreWindow?.makeKeyAndOrderFront(nil)
        restoreWindow = nil
    }
}

func presentOpenPanel(append: Bool, controller: PlayerController, restore window: NSWindow? = nil) {
    DispatchQueue.main.async {
        FilePanelPresenter.presentOpen(append: append, controller: controller, restore: window)
    }
}

func presentSkinPanel(controller: PlayerController, restore window: NSWindow? = nil) {
    DispatchQueue.main.async {
        FilePanelPresenter.presentSkin(controller: controller, restore: window)
    }
}
