import AppKit
import SwiftUI
import UlmCore

enum SnapshotMode: String {
    case all
    case local
    case companion
}

enum SnapshotSkin: String {
    case bone
    case charcoal
}

enum Snapshot {
    static func mode(from args: [String]) -> SnapshotMode {
        if let index = args.firstIndex(of: "--snapshot-mode"), args.indices.contains(index + 1) {
            return SnapshotMode(rawValue: args[index + 1]) ?? .all
        }
        return .all
    }

    static func skin(from args: [String]) -> SnapshotSkin {
        if let index = args.firstIndex(of: "--snapshot-skin"), args.indices.contains(index + 1) {
            return SnapshotSkin(rawValue: args[index + 1]) ?? .bone
        }
        return .bone
    }

    static func captureAll(
        controller: PlayerController,
        to directory: URL,
        mode: SnapshotMode = .all,
        skin: SnapshotSkin = .bone
    ) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        controller.snapshotLocked = true
        controller.followExternal = true
        controller.preferredSource = .auto
        controller.companion = nil
        controller.scale = .one
        controller.applyAppearance(skin == .charcoal ? .charcoal : .bone)
        seedDemo(controller)
        _ = controller.engine.stop()
        controller.companion = nil

        if mode == .all || mode == .local {
            try captureLocal(controller: controller, to: directory)
        }
        if mode == .all {
            try captureSettings(controller: controller, to: directory)
        }
        if mode == .all || mode == .companion {
            try captureCompanion(controller: controller, to: directory)
        }
        if mode == .all {
            try captureKeyStates(controller: controller, to: directory)
        }
        if mode == .all {
            controller.companion = nil
            controller.preferredSource = .local
            // Reset demo state so companion captures don't leak a selection or position into the hero.
            resetPlayingDemo(controller)
            try writeTower(controller: controller, dark: false, scale: .two, to: directory.appendingPathComponent("tower-bone-2x.png"))
            try writeTower(controller: controller, dark: true, scale: .two, to: directory.appendingPathComponent("tower-charcoal-2x.png"))
            try writeTower(controller: controller, dark: false, scale: .oneAndQuarter, to: directory.appendingPathComponent("tower-bone-1.25x.png"))
            try writeTower(controller: controller, dark: true, scale: .oneAndQuarter, to: directory.appendingPathComponent("tower-charcoal-1.25x.png"))
            try writeHeroPair(controller: controller, to: directory.appendingPathComponent("hero-pair-2x.png"))
        }
        controller.companion = nil
        controller.scale = .one
        controller.applyAppearance(.bone)
    }

    private static func captureLocal(controller: PlayerController, to directory: URL) throws {
        controller.companion = nil
        controller.preferredSource = .local
        _ = controller.engine.play()
        controller.scale = .one
        let main = MainPlayerView(controller: controller)
        try write(view: main, size: NSSize(width: 275, height: 116), to: directory.appendingPathComponent("main.png"))

        controller.mainShaded = true
        try write(view: main, size: NSSize(width: 275, height: 14), to: directory.appendingPathComponent("main-shade.png"))
        controller.mainShaded = false

        let eq = EqualizerView(controller: controller)
        try write(view: eq, size: NSSize(width: 275, height: 116), to: directory.appendingPathComponent("eq.png"))

        let playlist = PlaylistView(controller: controller)
        try write(
            view: playlist,
            size: NSSize(width: 275, height: 116),
            to: directory.appendingPathComponent("playlist.png")
        )

        // Use the same playing demo state as the tower captures.
        resetPlayingDemo(controller)
        controller.scale = .oneAndQuarter
        let quarter = scaledWindowSize(shaded: false, scale: .oneAndQuarter)
        try write(
            view: main,
            size: NSSize(width: quarter.width, height: quarter.height),
            to: directory.appendingPathComponent("main-1.25x.png")
        )

        controller.scale = .oneHalf
        try write(view: main, size: NSSize(width: 413, height: 174), to: directory.appendingPathComponent("main-1.5x.png"))

        controller.scale = .two
        try write(view: main, size: NSSize(width: 550, height: 232), to: directory.appendingPathComponent("main-2x.png"))
        controller.mainShaded = true
        try write(view: main, size: NSSize(width: 550, height: 28), to: directory.appendingPathComponent("main-shade-2x.png"))
        controller.mainShaded = false
        try write(view: eq, size: NSSize(width: 550, height: 232), to: directory.appendingPathComponent("eq-2x.png"))
        try write(
            view: playlist,
            size: NSSize(width: 550, height: 232),
            to: directory.appendingPathComponent("playlist-2x.png")
        )
        controller.scale = .one
        _ = controller.engine.stop()
    }

    private static func captureCompanion(controller: PlayerController, to directory: URL) throws {
        _ = controller.engine.stop()
        controller.followExternal = true
        controller.preferredSource = .spotify
        controller.companion = ExternalTrack(
            source: .spotify,
            title: "Nude",
            artist: "Radiohead",
            album: "In Rainbows",
            durationSecs: 255,
            positionSecs: 72,
            playing: true,
            shuffle: true,
            repeatMode: .all
        )
        controller.spotifySession.seedSnapshotList()
        controller.companionPlaylistPane = .list
        controller.selectedPlaylistIndex = 2
        let main = MainPlayerView(controller: controller)
        let eq = EqualizerView(controller: controller)
        let playlist = PlaylistView(controller: controller)

        controller.applyAppearance(.bone)
        controller.scale = .one
        try write(view: main, size: NSSize(width: 275, height: 116), to: directory.appendingPathComponent("companion-disabled-bone-1x.png"))
        controller.scale = .oneHalf
        try write(view: main, size: NSSize(width: 413, height: 174), to: directory.appendingPathComponent("companion-disabled-bone-1.5x.png"))
        controller.scale = .two
        try write(
            view: main,
            size: NSSize(width: 550, height: 232),
            to: directory.appendingPathComponent("companion-spotify-2x.png")
        )
        try write(
            view: eq,
            size: NSSize(width: 550, height: 232),
            to: directory.appendingPathComponent("companion-eq-2x.png")
        )
        controller.scale = .one
        try write(
            view: playlist,
            size: NSSize(width: 275, height: 116),
            to: directory.appendingPathComponent("companion-playlist-1x.png")
        )
        controller.scale = .oneHalf
        try write(
            view: playlist,
            size: NSSize(width: 413, height: 174),
            to: directory.appendingPathComponent("companion-playlist-1.5x.png")
        )
        controller.scale = .two
        try write(
            view: playlist,
            size: NSSize(width: 550, height: 232),
            to: directory.appendingPathComponent("companion-playlist-2x.png")
        )
        controller.visMode = .vu
        try write(
            view: main,
            size: NSSize(width: 550, height: 232),
            to: directory.appendingPathComponent("companion-vu-2x.png")
        )
        controller.visMode = .spectrum

        controller.applyAppearance(.charcoal)
        controller.scale = .one
        try write(view: main, size: NSSize(width: 275, height: 116), to: directory.appendingPathComponent("companion-disabled-charcoal-1x.png"))
        controller.scale = .oneHalf
        try write(view: main, size: NSSize(width: 413, height: 174), to: directory.appendingPathComponent("companion-disabled-charcoal-1.5x.png"))
        controller.scale = .two
        try write(view: main, size: NSSize(width: 550, height: 232), to: directory.appendingPathComponent("companion-disabled-charcoal-2x.png"))
        controller.scale = .one
        try write(view: playlist, size: NSSize(width: 275, height: 116), to: directory.appendingPathComponent("companion-playlist-charcoal-1x.png"))
        controller.scale = .oneHalf
        try write(view: playlist, size: NSSize(width: 413, height: 174), to: directory.appendingPathComponent("companion-playlist-charcoal-1.5x.png"))
        controller.applyAppearance(.bone)
        controller.companion = nil
        controller.preferredSource = .auto
        controller.scale = .one
    }

    private static func captureKeyStates(controller: PlayerController, to directory: URL) throws {
        controller.companion = nil
        controller.preferredSource = .local
        let strip = KeyStateStripView(controller: controller)
        try write(view: strip, size: strip.logicalSize, to: directory.appendingPathComponent("key-states.png"))
    }

    private static func captureSettings(controller: PlayerController, to directory: URL) throws {
        controller.companion = nil
        controller.applyAppearance(.bone)
        SettingsModel.playerSnapshotPath = true
        let settings = SettingsModel(player: controller)
        let host = NSHostingView(rootView: SettingsView(model: settings))
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 1480)
        try write(view: host, size: host.frame.size, to: directory.appendingPathComponent("settings.png"))
        try write(view: host, size: host.frame.size, to: directory.appendingPathComponent("settings-ytm.png"))
        SettingsModel.playerSnapshotPath = false
    }

    private static func seedDemo(_ controller: PlayerController) {
        if controller.engine.playlistLength == 0 {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("ulm-snap-\(ProcessInfo.processInfo.processIdentifier)")
            try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            let titles = ["study-no-4", "grid-and-measure", "warm-grey", "ten-bands", "shade-mode"]
            let lengths = [12.0, 222.0, 198.0, 145.0, 87.0]
            for (i, name) in titles.enumerated() {
                let url = tmp.appendingPathComponent("\(name).wav")
                try? writeTone(url, frequency: 220 + Double(i) * 110, seconds: lengths[i])
                _ = controller.engine.playlistAdd(url.path)
            }
            _ = controller.engine.playlistPlay(index: 0)
            _ = controller.engine.render(frames: 4096)
            _ = controller.engine.seek(seconds: 1.2)
        }
        _ = controller.engine.applyPreset("Rock")
        controller.engine.volume = 0.78
        controller.selectedPlaylistIndex = 0
    }

    private static func resetPlayingDemo(_ controller: PlayerController) {
        controller.selectedPlaylistIndex = 0
        _ = controller.engine.playlistPlay(index: 0)
        _ = controller.engine.render(frames: 4096)
        _ = controller.engine.seek(seconds: 1.2)
    }

    static func write(view: NSView, size: NSSize, to url: URL) throws {
        view.frame = NSRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw SnapshotError.captureFailed
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw SnapshotError.captureFailed
        }
        try data.write(to: url)
    }

    private static func writeTower(
        controller: PlayerController,
        dark: Bool,
        scale: IntegerScale,
        to url: URL
    ) throws {
        controller.applyAppearance(dark ? .charcoal : .bone)
        controller.scale = scale
        let tower = try renderTower(controller: controller)
        let pad: CGFloat = 96
        let canvas = NSImage(size: NSSize(width: tower.size.width + pad * 2, height: tower.size.height + pad * 2))
        canvas.lockFocus()
        NSColor(srgbRed: 250 / 255, green: 249 / 255, blue: 246 / 255, alpha: 1).setFill()
        NSRect(origin: .zero, size: canvas.size).fill()
        tower.draw(at: NSPoint(x: pad, y: pad), from: .zero, operation: .copy, fraction: 1)
        canvas.unlockFocus()
        try writeImage(canvas, to: url)
    }

    private static func writeHeroPair(controller: PlayerController, to url: URL) throws {
        controller.scale = .two
        controller.applyAppearance(.bone)
        let bone = try renderTower(controller: controller)
        controller.applyAppearance(.charcoal)
        let charcoal = try renderTower(controller: controller)
        let pad: CGFloat = 96
        let gap: CGFloat = 72
        let size = NSSize(
            width: pad * 2 + bone.size.width + gap + charcoal.size.width,
            height: pad * 2 + max(bone.size.height, charcoal.size.height)
        )
        let canvas = NSImage(size: size)
        canvas.lockFocus()
        NSColor(srgbRed: 250 / 255, green: 249 / 255, blue: 246 / 255, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        bone.draw(at: NSPoint(x: pad, y: pad), from: .zero, operation: .copy, fraction: 1)
        charcoal.draw(
            at: NSPoint(x: pad + bone.size.width + gap, y: pad),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        canvas.unlockFocus()
        try writeImage(canvas, to: url)
    }

    private static func renderTower(controller: PlayerController) throws -> NSImage {
        let scaled = scaledWindowSize(shaded: false, scale: controller.scale)
        let size = NSSize(width: scaled.width, height: scaled.height)
        let main = MainPlayerView(controller: controller)
        let eq = EqualizerView(controller: controller)
        let playlist = PlaylistView(controller: controller)
        main.docked = DockedEdges(bottom: true)
        eq.docked = DockedEdges(top: true, bottom: true)
        playlist.docked = DockedEdges(top: true)
        let mainImage = try image(of: main, size: size)
        let eqImage = try image(of: eq, size: size)
        let playlistImage = try image(of: playlist, size: size)
        let tower = NSImage(size: NSSize(width: size.width, height: size.height * 3))
        tower.lockFocus()
        // AppKit y-up: playlist at the bottom, main at the top.
        playlistImage.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
        eqImage.draw(at: NSPoint(x: 0, y: size.height), from: .zero, operation: .copy, fraction: 1)
        mainImage.draw(at: NSPoint(x: 0, y: size.height * 2), from: .zero, operation: .copy, fraction: 1)
        tower.unlockFocus()
        return tower
    }

    private static func image(of view: NSView, size: NSSize) throws -> NSImage {
        view.frame = NSRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw SnapshotError.captureFailed
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    private static func writeImage(_ image: NSImage, to url: URL) throws {
        guard
            let tiff = image.tiffRepresentation,
            let rep = NSBitmapImageRep(data: tiff),
            let data = rep.representation(using: .png, properties: [:])
        else {
            throw SnapshotError.captureFailed
        }
        try data.write(to: url)
    }
}

/// Side-by-side enabled and disabled keys for both studio skins.
final class KeyStateStripView: NSView {
    unowned let controller: PlayerController

    init(controller: PlayerController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    var logicalSize: NSSize { NSSize(width: 560, height: 248) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 250 / 255, green: 249 / 255, blue: 246 / 255, alpha: 1).setFill()
        bounds.fill()
        drawBand(dark: false, y: 8)
        drawBand(dark: true, y: 128)
    }

    private func drawBand(dark: Bool, y: CGFloat) {
        controller.applyAppearance(dark ? .charcoal : .bone)
        let chrome = MainPlayerView(controller: controller)
        let rows: [(String, CGFloat, IntegerScale)] = [
            (dark ? "CHARCOAL 1×" : "BONE 1×", y + 18, .one),
            (dark ? "CHARCOAL 1.5×" : "BONE 1.5×", y + 58, .oneHalf),
        ]
        for (label, rowY, scale) in rows {
            controller.scale = scale
            let factor = CGFloat(scale.factor)
            StudioType.draw(label, at: NSPoint(x: 12, y: rowY + 2), color: NSColor(srgbRed: 90 / 255, green: 86 / 255, blue: 80 / 255, alpha: 1), size: 9, weight: .medium)
            controller.palette.panel.setFill()
            NSRect(x: 118, y: rowY - 4, width: 430, height: 13 * factor + 8).fill()
            NSGraphicsContext.current?.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: 126, yBy: rowY)
            transform.concat()
            chrome.frame = NSRect(x: 0, y: 0, width: 275 * factor, height: 116 * factor)
            drawPair(chrome, x: 0, enabled: true, label: "EQ")
            drawPair(chrome, x: 36, enabled: false, label: "EQ")
            drawPair(chrome, x: 80, enabled: true, label: "ADD")
            drawPair(chrome, x: 116, enabled: false, label: "ADD")
            drawPair(chrome, x: 160, enabled: true, label: "OPEN")
            drawPair(chrome, x: 208, enabled: false, label: "OPEN")
            NSGraphicsContext.current?.restoreGraphicsState()
        }
        controller.scale = .one
    }

    private func drawPair(_ chrome: MainPlayerView, x: CGFloat, enabled: Bool, label: String) {
        chrome.drawKey(
            enabled ? "on-\(label)" : "off-\(label)",
            rect: NSRect(x: x, y: 0, width: 32, height: 13),
            label: label,
            active: false,
            enabled: enabled
        )
    }
}

enum SnapshotError: Error {
    case captureFailed
}

private func writeTone(_ url: URL, frequency: Double, seconds: Double = 12) throws {
    let sampleRate: Int32 = 22050
    let frames = Int(22050 * seconds)
    var data = Data()
    func append32(_ value: Int32) {
        var v = value.littleEndian
        data.append(Data(bytes: &v, count: 4))
    }
    func append16(_ value: Int16) {
        var v = value.littleEndian
        data.append(Data(bytes: &v, count: 2))
    }
    data.append(contentsOf: Array("RIFF".utf8))
    append32(Int32(36 + frames * 2))
    data.append(contentsOf: Array("WAVE".utf8))
    data.append(contentsOf: Array("fmt ".utf8))
    append32(16)
    append16(1)
    append16(1)
    append32(sampleRate)
    append32(sampleRate * 2)
    append16(2)
    append16(16)
    data.append(contentsOf: Array("data".utf8))
    append32(Int32(frames * 2))
    for i in 0..<frames {
        let sample = Int16(sin(Double(i) * 2 * Double.pi * frequency / Double(sampleRate)) * 12000)
        append16(sample)
    }
    try data.write(to: url)
}
