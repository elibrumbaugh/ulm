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

/// Owns the engine, skin, and compact window state.
final class PlayerController {
    let engine: UlmEngineHandle
    var palette: SkinPalette
    var skinPath: String
    var appearance: StudioAppearance = .bone
    var scale: IntegerScale
    var visOscilloscope = false
    var showRemaining = false
    var eqVisible = true
    var playlistVisible = true
    var mainShaded = false
    var eqShaded = false
    var playlistShaded = false
    var playlistHeight: Double = CompactMetrics.height
    var selectedPlaylistIndex: Int = 0
    var lastError: String?
    var onChange: (() -> Void)?
    var followExternal: Bool
    var companion: ExternalTrack?
    var companionNote: String?
    var companionMonitor: ExternalNowPlayingMonitor?
    var liveVisualizerEnabled: Bool
    var alwaysOnTop: Bool
    let companionTap = CompanionAudioTap()
    let spotifySession = SpotifySession()
    private var spotifyPolling = false

    init(headless: Bool = false) {
        engine = UlmEngineHandle(headless: headless)
        skinPath = defaultStudioSkinPath()
        palette = SkinPalette.load(path: skinPath) ?? .studioFallback
        scale = IntegerScale.launchDefault
        engine.volume = 0.8
        engine.eqEnabled = true
        if UserDefaults.standard.object(forKey: "ulm.followExternal") == nil {
            followExternal = true
        } else {
            followExternal = UserDefaults.standard.bool(forKey: "ulm.followExternal")
        }
        if UserDefaults.standard.object(forKey: "ulm.liveVisualizer") == nil {
            liveVisualizerEnabled = true
        } else {
            liveVisualizerEnabled = UserDefaults.standard.bool(forKey: "ulm.liveVisualizer")
        }
        alwaysOnTop = UserDefaults.standard.bool(forKey: "ulm.alwaysOnTop")
    }

    var showingCompanion: Bool {
        companionOwner(
            localState: engine.state,
            followEnabled: followExternal,
            external: companion
        ) == .external
    }

    var displayTitle: String {
        if showingCompanion, let companion {
            return companion.title
        }
        return model.currentTitle
    }

    var displayPosition: Double? {
        if showingCompanion {
            return companion?.positionSecs
        }
        return engine.positionSecs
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
        UserDefaults.standard.set(enabled, forKey: "ulm.followExternal")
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
        UserDefaults.standard.set(enabled, forKey: "ulm.alwaysOnTop")
        refresh()
    }

    func toggleAlwaysOnTop() {
        setAlwaysOnTop(!alwaysOnTop)
    }

    func setLiveVisualizer(_ enabled: Bool) {
        liveVisualizerEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "ulm.liveVisualizer")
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

    var showingSpotifyQueue: Bool {
        showingCompanion && companion?.source == .spotify && spotifySession.connected
            && !spotifySession.queue.rows.isEmpty
    }

    var spotifyQueueRows: [SpotifyQueueItem] {
        spotifySession.queue.rows
    }

    var playlistHint: String {
        if showingCompanion, companion?.source == .spotify, !spotifySession.connected {
            return "Connect Spotify Queue in Settings"
        }
        return "Drop files or press Open"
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
        if showingCompanion { return }
        let next = max(0, engine.positionSecs + delta)
        _ = engine.seek(seconds: next)
        refresh()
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
