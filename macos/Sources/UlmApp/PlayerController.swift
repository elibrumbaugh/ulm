import AppKit
import Foundation
import UlmCore
import UniformTypeIdentifiers

let audioExtensions: Set<String> = ["mp3", "flac", "aac", "m4a", "ogg", "wav", "aiff", "aif"]
let playlistExtensions: Set<String> = ["m3u", "m3u8", "pls"]
let skinExtensions: Set<String> = ["wsz", "ulmskin", "zip"]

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

    init(headless: Bool = false) {
        engine = UlmEngineHandle(headless: headless)
        skinPath = defaultStudioSkinPath()
        palette = SkinPalette.load(path: skinPath) ?? .studioFallback
        let backing = NSScreen.main?.backingScaleFactor ?? 1
        scale = backing >= 2 ? .two : .one
        engine.volume = 0.8
        engine.eqEnabled = true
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
        if engine.state == .playing {
            _ = engine.pause()
        } else {
            _ = engine.play()
        }
        refresh()
    }

    func seek(by delta: Double) {
        let next = max(0, engine.positionSecs + delta)
        _ = engine.seek(seconds: next)
        refresh()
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

func presentOpenPanel(append: Bool, controller: PlayerController) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = true
    panel.canChooseFiles = true
    panel.allowedContentTypes = []
    panel.message = append ? "Add files or folders to the playlist" : "Open audio files or playlists"
    if panel.runModal() == .OK {
        controller.openPaths(panel.urls, append: append)
    }
}

func presentSkinPanel(controller: PlayerController) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = true
    panel.canChooseFiles = true
    panel.message = "Load a user-supplied .wsz archive or ulm-skin directory"
    if panel.runModal() == .OK, let url = panel.url {
        _ = controller.loadSkin(path: url.path)
    }
}
