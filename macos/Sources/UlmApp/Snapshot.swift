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
            try captureMenuBar(to: directory)
        }
        if mode == .all || mode == .companion {
            try captureCompanion(controller: controller, to: directory)
        }
        if mode == .all {
            try captureKeyStates(controller: controller, to: directory)
            try captureMiniGlyphSheet(to: directory)
        }
        if mode == .all {
            try captureMini(controller: controller, to: directory)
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
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 1680)
        try write(view: host, size: host.frame.size, to: directory.appendingPathComponent("settings.png"))
        try write(view: host, size: host.frame.size, to: directory.appendingPathComponent("settings-ytm.png"))
        SettingsModel.playerSnapshotPath = false
    }

    /// Believable menu-bar proof: light and dark strips with the Ulm extra,
    /// plus the open status menu. Drawn rather than captured from NSStatusBar
    /// so `--snapshot` stays headless.
    private static func captureMenuBar(to directory: URL) throws {
        let title = menuBarDisplayTitle(
            hasCurrentTrack: true,
            title: "Nude",
            artist: "Radiohead",
            style: .artistTitle,
            measure: MenuBarController.measureTitle
        )
        let pausedTitle = title
        let canvas = NSImage(size: NSSize(width: 920, height: 520))
        canvas.lockFocus()
        NSColor(srgbRed: 232 / 255, green: 228 / 255, blue: 220 / 255, alpha: 1).setFill()
        NSRect(origin: .zero, size: canvas.size).fill()

        drawMenuBarStrip(
            in: NSRect(x: 40, y: 456, width: 840, height: 28),
            dark: false,
            title: title,
            paused: false
        )
        drawMenuBarStrip(
            in: NSRect(x: 40, y: 412, width: 840, height: 28),
            dark: true,
            title: pausedTitle,
            paused: true
        )
        drawOpenMenu(at: NSPoint(x: 548, y: 168), dark: false)
        canvas.unlockFocus()
        try writeImage(canvas, to: directory.appendingPathComponent("menubar-title.png"))
    }

    private static func drawMenuBarStrip(in rect: NSRect, dark: Bool, title: String, paused: Bool) {
        let fill = dark
            ? NSColor(srgbRed: 28 / 255, green: 28 / 255, blue: 30 / 255, alpha: 1)
            : NSColor(srgbRed: 246 / 255, green: 246 / 255, blue: 246 / 255, alpha: 1)
        fill.setFill()
        rect.fill()
        let hairline = dark
            ? NSColor(srgbRed: 58 / 255, green: 58 / 255, blue: 60 / 255, alpha: 1)
            : NSColor(srgbRed: 210 / 255, green: 210 / 255, blue: 212 / 255, alpha: 1)
        hairline.setFill()
        NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1).fill()

        let ink = dark ? NSColor.white : NSColor.black
        let secondary = dark
            ? NSColor(srgbRed: 152 / 255, green: 152 / 255, blue: 157 / 255, alpha: 1)
            : NSColor(srgbRed: 108 / 255, green: 108 / 255, blue: 112 / 255, alpha: 1)
        let font = NSFont.menuBarFont(ofSize: 0)
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let appAttrs: [NSAttributedString.Key: Any] = [
            .font: bold,
            .foregroundColor: ink,
        ]
        ("Ulm" as NSString).draw(at: NSPoint(x: rect.minX + 14, y: rect.minY + 6), withAttributes: appAttrs)

        let icon = tintedTemplateIcon(MenuBarController.templateIcon(), color: ink)
        let iconRect = NSRect(x: rect.maxX - 318, y: rect.minY + 5, width: 18, height: 18)
        icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)

        let titleColor = paused ? secondary : ink
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: titleColor,
        ]
        (title as NSString).draw(
            at: NSPoint(x: iconRect.maxX + 4, y: rect.minY + 6),
            withAttributes: titleAttrs
        )

        let clockAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: ink,
        ]
        ("9:41" as NSString).draw(at: NSPoint(x: rect.maxX - 48, y: rect.minY + 6), withAttributes: clockAttrs)
    }

    private static func tintedTemplateIcon(_ image: NSImage, color: NSColor) -> NSImage {
        let tinted = NSImage(size: image.size)
        tinted.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: image.size), from: .zero, operation: .sourceOver, fraction: 1)
        color.set()
        NSRect(origin: .zero, size: image.size).fill(using: .sourceAtop)
        tinted.unlockFocus()
        return tinted
    }

    private static func drawOpenMenu(at origin: NSPoint, dark: Bool) {
        let width: CGFloat = 248
        let rows: [(String, Bool, Bool)] = [
            ("Nude · Radiohead · Spotify", false, false),
            ("", false, true),
            ("Pause", true, false),
            ("Next", true, false),
            ("Previous", true, false),
            ("Like", true, false),
            ("", false, true),
            ("Show Ulm", true, false),
            ("Settings…", true, false),
            ("Quit Ulm", true, false),
        ]
        let rowHeight: CGFloat = 22
        var height: CGFloat = 10
        for row in rows {
            height += row.2 ? 9 : rowHeight
        }
        let rect = NSRect(x: origin.x, y: origin.y, width: width, height: height)
        let fill = dark
            ? NSColor(srgbRed: 40 / 255, green: 40 / 255, blue: 42 / 255, alpha: 1)
            : NSColor(srgbRed: 246 / 255, green: 246 / 255, blue: 246 / 255, alpha: 0.96)
        fill.setFill()
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        path.fill()
        (dark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.12)).setStroke()
        path.lineWidth = 1
        path.stroke()

        var y = rect.maxY - 6
        let font = NSFont.menuFont(ofSize: 13)
        for row in rows {
            if row.2 {
                y -= 9
                (dark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.12)).setFill()
                NSRect(x: rect.minX + 10, y: y + 4, width: width - 20, height: 1).fill()
                continue
            }
            y -= rowHeight
            let color: NSColor
            if !row.1 {
                color = dark
                    ? NSColor(srgbRed: 152 / 255, green: 152 / 255, blue: 157 / 255, alpha: 1)
                    : NSColor(srgbRed: 108 / 255, green: 108 / 255, blue: 112 / 255, alpha: 1)
            } else {
                color = dark ? .white : .black
            }
            (row.0 as NSString).draw(
                at: NSPoint(x: rect.minX + 14, y: y + 3),
                withAttributes: [
                    .font: font,
                    .foregroundColor: color,
                ]
            )
        }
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

    private static func captureMiniGlyphSheet(to directory: URL) throws {
        let glyphs: [(MiniGlyphKind, String)] = [
            (.previous, "PREV"), (.play, "PLAY"), (.pause, "PAUSE"), (.next, "NEXT"), (.expand, "EXPAND"),
        ]
        let scales: [CGFloat] = [1, 1.25, 1.5, 2]
        let zoom: CGFloat = 4
        let key = NSSize(width: 32, height: 22)
        let cell = NSSize(width: key.width * zoom + 16, height: key.height * zoom + 28)
        let cols = glyphs.count
        let rows = scales.count * 2
        let image = NSImage(size: NSSize(width: CGFloat(cols) * cell.width + 24, height: CGFloat(rows) * cell.height + 24))
        image.lockFocus()
        NSColor(srgbRed: 232 / 255, green: 228 / 255, blue: 220 / 255, alpha: 1).setFill()
        NSRect(origin: .zero, size: image.size).fill()
        for (rowScale, scale) in scales.enumerated() {
            for skin in 0..<2 {
                let dark = skin == 1
                let row = rowScale * 2 + skin
                for (col, glyph) in glyphs.enumerated() {
                    let origin = NSPoint(
                        x: 12 + CGFloat(col) * cell.width,
                        y: image.size.height - 12 - CGFloat(row + 1) * cell.height
                    )
                    let keyRect = NSRect(
                        x: origin.x + 8,
                        y: origin.y + 18,
                        width: key.width * zoom,
                        height: key.height * zoom
                    )
                    let play = glyph.0 == .play || glyph.0 == .pause
                    let bg = play
                        ? NSColor(srgbRed: 228 / 255, green: 60 / 255, blue: 25 / 255, alpha: 1)
                        : (dark ? NSColor(srgbRed: 38 / 255, green: 38 / 255, blue: 36 / 255, alpha: 1)
                           : NSColor(srgbRed: 242 / 255, green: 234 / 255, blue: 227 / 255, alpha: 1))
                    bg.setFill()
                    NSBezierPath(roundedRect: keyRect, xRadius: 6, yRadius: 6).fill()
                    let logical = LogicalRect(x: 0, y: 0, width: Double(key.width), height: Double(key.height))
                    let layout = miniGlyphLayout(kind: glyph.0, key: logical, backingScale: Double(scale))
                    let ink: NSColor = play ? .white : (dark
                        ? NSColor(srgbRed: 243 / 255, green: 241 / 255, blue: 236 / 255, alpha: 1)
                        : NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 1))
                    ink.setFill()
                    ink.setStroke()
                    for bar in layout.bars {
                        NSRect(
                            x: keyRect.minX + CGFloat(bar.x) * zoom,
                            y: keyRect.maxY - CGFloat(bar.y + bar.height) * zoom,
                            width: CGFloat(bar.width) * zoom,
                            height: CGFloat(bar.height) * zoom
                        ).fill()
                    }
                    if let triangle = layout.triangle {
                        let path = NSBezierPath()
                        path.move(to: NSPoint(
                            x: keyRect.minX + CGFloat(triangle.baseX) * zoom,
                            y: keyRect.maxY - CGFloat(triangle.midY - triangle.halfHeight) * zoom
                        ))
                        path.line(to: NSPoint(
                            x: keyRect.minX + CGFloat(triangle.tipX) * zoom,
                            y: keyRect.maxY - CGFloat(triangle.midY) * zoom
                        ))
                        path.line(to: NSPoint(
                            x: keyRect.minX + CGFloat(triangle.baseX) * zoom,
                            y: keyRect.maxY - CGFloat(triangle.midY + triangle.halfHeight) * zoom
                        ))
                        path.close()
                        path.fill()
                    }
                    if let expand = layout.expand {
                        let path = NSBezierPath(rect: NSRect(
                            x: keyRect.minX + CGFloat(expand.x) * zoom,
                            y: keyRect.maxY - CGFloat(expand.y + expand.height) * zoom,
                            width: CGFloat(expand.width) * zoom,
                            height: CGFloat(expand.height) * zoom
                        ))
                        path.lineWidth = 1.25 * zoom
                        path.stroke()
                    }
                    StudioType.draw(
                        "\(glyph.1) \(scale)× \(dark ? "C" : "B")",
                        at: NSPoint(x: origin.x + 8, y: origin.y + 2),
                        color: NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 1),
                        size: 9,
                        weight: .medium
                    )
                }
            }
        }
        image.unlockFocus()
        try writeImage(image, to: directory.appendingPathComponent("mini-keys-4x.png"))
    }

    private static func captureMini(controller: PlayerController, to directory: URL) throws {
        MiniGlass.snapshotCapture = true
        defer { MiniGlass.snapshotCapture = false }
        controller.companion = nil
        controller.preferredSource = .local
        _ = controller.engine.play()
        let duration = controller.engine.durationSecs
        if duration > 1 {
            _ = controller.engine.seek(seconds: duration * 0.42)
        }

        let boardPad: CGFloat = 48
        let labelCol: CGFloat = 28
        let colGap: CGFloat = 36
        let rowGap: CGFloat = 44
        let shadowPad: CGFloat = 18
        let layouts = MiniLayout.allCases
        let sizes = MiniSize.allCases
        let ink = NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 1)

        func columnWidth(layout: MiniLayout) -> CGFloat {
            CGFloat(miniWindowSize(layout: layout, size: .large).width) + shadowPad * 2
        }

        let skinWidth = labelCol + layouts.reduce(CGFloat(0)) { $0 + columnWidth(layout: $1) } + colGap * 2
        let boardWidth = boardPad * 2 + skinWidth + 56 + skinWidth
        var boardHeight = boardPad + 22 + 22
        for size in sizes {
            var rowH: CGFloat = 0
            for layout in layouts {
                rowH = max(rowH, CGFloat(miniWindowSize(layout: layout, size: size).height) + shadowPad * 2)
            }
            boardHeight += rowH + rowGap
        }
        boardHeight += 28 + 160 + shadowPad * 2 + boardPad

        let board = NSImage(size: NSSize(width: boardWidth, height: boardHeight))
        board.lockFocus()
        NSColor(srgbRed: 232 / 255, green: 228 / 255, blue: 220 / 255, alpha: 1).setFill()
        NSRect(origin: .zero, size: board.size).fill()

        func miniImage(
            layout: MiniLayout,
            size: MiniSize,
            cover: MiniDemoArt.Cover?,
            hover: Bool
        ) throws -> NSImage {
            controller.mini.layout = layout
            controller.mini.size = size
            let dim = miniWindowSize(layout: layout, size: size)
            let view = MiniPlayerView(controller: controller)
            view.art = cover?.image
            // Small chrome must prove truncation, so S uses a title that cannot fit.
            view.demoTitle = size == .small ? "Soft Machines for Leaving the North Harbour" : cover?.title
            view.demoArtist = cover?.artist
            view.snapshotHover = hover
            view.hoverProgress = hover ? 1 : 0
            view.frame = NSRect(x: 0, y: 0, width: dim.width, height: dim.height)
            view.prepareSnapshot()
            let host = MiniGlass.makeHost(
                chrome: view,
                size: size,
                dark: controller.settingsUsesDarkChrome
            )
            let raw = try Snapshot.image(of: host, size: NSSize(width: dim.width, height: dim.height))
            return framedMini(raw, size: size)
        }

        func drawSkin(dark: Bool, originX: CGFloat) throws {
            controller.applyAppearance(dark ? .charcoal : .bone)
            StudioType.draw(
                dark ? "CHARCOAL" : "BONE",
                at: NSPoint(x: originX, y: boardHeight - boardPad - 12),
                color: ink,
                size: 11,
                weight: .medium,
                tracking: 1.4
            )
            var headerX = originX + labelCol
            for layout in layouts {
                StudioType.draw(
                    layout.menuTitle.uppercased(),
                    at: NSPoint(x: headerX + shadowPad, y: boardHeight - boardPad - 34),
                    color: ink,
                    size: 10,
                    weight: .medium,
                    tracking: 1.2
                )
                headerX += columnWidth(layout: layout) + colGap
            }
            var yTop = boardPad + 44
            for (row, size) in sizes.enumerated() {
                StudioType.draw(
                    size.menuTitle,
                    at: NSPoint(x: originX, y: boardHeight - yTop - 18),
                    color: ink,
                    size: 11,
                    weight: .medium,
                    tracking: 1.0
                )
                var x = originX + labelCol
                var rowH: CGFloat = 0
                let cover = MiniDemoArt.cover(at: row)
                for layout in layouts {
                    let image = try miniImage(layout: layout, size: size, cover: cover, hover: false)
                    let drawY = boardHeight - yTop - image.size.height
                    image.draw(at: NSPoint(x: x, y: drawY), from: .zero, operation: .sourceOver, fraction: 1)
                    x += columnWidth(layout: layout) + colGap
                    rowH = max(rowH, image.size.height)
                }
                yTop += rowH + rowGap
            }
        }

        try drawSkin(dark: false, originX: boardPad)
        try drawSkin(dark: true, originX: boardPad + skinWidth + 56)

        let footerTop = boardHeight - boardPad - 160 - shadowPad * 2 - 22
        let footerY = boardPad
        controller.applyAppearance(.bone)
        let boneNone = try miniImage(layout: .tile, size: .medium, cover: nil, hover: false)
        boneNone.draw(at: NSPoint(x: boardPad + labelCol, y: footerY), from: .zero, operation: .sourceOver, fraction: 1)
        StudioType.draw("NO ART", at: NSPoint(x: boardPad + labelCol, y: footerY + boneNone.size.height + 4), color: ink, size: 10, weight: .medium, tracking: 1.2)
        let hoverCover = MiniDemoArt.cover(at: 1)
        let boneHover = try miniImage(layout: .tile, size: .medium, cover: hoverCover, hover: true)
        boneHover.draw(at: NSPoint(x: boardPad + labelCol + 200, y: footerY), from: .zero, operation: .sourceOver, fraction: 1)
        StudioType.draw("TILE HOVER", at: NSPoint(x: boardPad + labelCol + 200, y: footerY + boneHover.size.height + 4), color: ink, size: 10, weight: .medium, tracking: 1.2)

        controller.applyAppearance(.charcoal)
        let charcoalNone = try miniImage(layout: .tile, size: .medium, cover: nil, hover: false)
        charcoalNone.draw(at: NSPoint(x: boardPad + skinWidth + 56 + labelCol, y: footerY), from: .zero, operation: .sourceOver, fraction: 1)
        StudioType.draw("NO ART", at: NSPoint(x: boardPad + skinWidth + 56 + labelCol, y: footerY + charcoalNone.size.height + 4), color: ink, size: 10, weight: .medium, tracking: 1.2)
        let charcoalHover = try miniImage(layout: .tile, size: .medium, cover: hoverCover, hover: true)
        charcoalHover.draw(at: NSPoint(x: boardPad + skinWidth + 56 + labelCol + 200, y: footerY), from: .zero, operation: .sourceOver, fraction: 1)
        StudioType.draw("TILE HOVER", at: NSPoint(x: boardPad + skinWidth + 56 + labelCol + 200, y: footerY + charcoalHover.size.height + 4), color: ink, size: 10, weight: .medium, tracking: 1.2)
        _ = footerTop

        board.unlockFocus()
        try writeImage(board, to: directory.appendingPathComponent("mini-board.png"))

        controller.applyAppearance(.bone)
        let tileCover = MiniDemoArt.cover(at: 4)
        let deckCover = MiniDemoArt.cover(at: 1)
        let tileImage = try miniImage(layout: .tile, size: .medium, cover: tileCover, hover: false)
        let deckImage = try miniImage(layout: .deck, size: .medium, cover: deckCover, hover: false)
        let desktop = NSImage(size: NSSize(width: 1200, height: 760))
        desktop.lockFocus()
        drawDesktopWallpaper(in: NSRect(x: 0, y: 0, width: 1200, height: 760))
        drawDesktopMenuBar(width: 1200, height: 760)
        drawBlurredWindowCorner()
        tileImage.draw(at: NSPoint(x: 1200 - tileImage.size.width - 36, y: 760 - 28 - tileImage.size.height - 28), from: .zero, operation: .sourceOver, fraction: 1)
        deckImage.draw(at: NSPoint(x: 1200 - tileImage.size.width - deckImage.size.width - 64, y: 760 - 28 - deckImage.size.height - 28), from: .zero, operation: .sourceOver, fraction: 1)
        desktop.unlockFocus()
        try writeImage(desktop, to: directory.appendingPathComponent("mini-on-desktop.png"))

        controller.applyAppearance(.bone)
        let stripCover = MiniDemoArt.cover(at: 2)
        for size in MiniSize.allCases {
            let image = try miniImage(layout: .strip, size: size, cover: stripCover, hover: false)
            try writeImage(image, to: directory.appendingPathComponent("mini-strip-\(size.rawValue).png"))
        }

        let bright = MiniDemoArt.cover(at: 4)
        for (name, darkWall) in [("light", false), ("dark", true)] {
            let deck = try miniImage(layout: .deck, size: .medium, cover: deckCover, hover: false)
            let strip = try miniImage(layout: .strip, size: .medium, cover: stripCover, hover: false)
            let canvas = NSImage(size: NSSize(width: 560, height: 460))
            canvas.lockFocus()
            drawProofWallpaper(dark: darkWall, in: NSRect(x: 0, y: 0, width: 560, height: 460))
            deck.draw(at: NSPoint(x: 36, y: 36), from: .zero, operation: .sourceOver, fraction: 1)
            strip.draw(at: NSPoint(x: 36, y: 460 - strip.size.height - 28), from: .zero, operation: .sourceOver, fraction: 1)
            canvas.unlockFocus()
            try writeImage(canvas, to: directory.appendingPathComponent("mini-glass-\(name).png"))
        }
        let hover = try miniImage(layout: .tile, size: .medium, cover: bright, hover: true)
        let tileCanvas = NSImage(size: NSSize(width: hover.size.width + 48, height: hover.size.height + 48))
        tileCanvas.lockFocus()
        drawProofWallpaper(dark: false, in: NSRect(origin: .zero, size: tileCanvas.size))
        hover.draw(at: NSPoint(x: 24, y: 24), from: .zero, operation: .sourceOver, fraction: 1)
        tileCanvas.unlockFocus()
        try writeImage(tileCanvas, to: directory.appendingPathComponent("mini-tile-hover-bright.png"))

        controller.mini = .default
        controller.applyAppearance(.bone)
        _ = controller.engine.stop()
    }

    private static func drawProofWallpaper(dark: Bool, in rect: NSRect) {
        if dark {
            NSColor(srgbRed: 28 / 255, green: 32 / 255, blue: 40 / 255, alpha: 1).setFill()
        } else {
            NSColor(srgbRed: 214 / 255, green: 222 / 255, blue: 232 / 255, alpha: 1).setFill()
        }
        rect.fill()
        (dark ? NSColor(srgbRed: 70 / 255, green: 90 / 255, blue: 120 / 255, alpha: 1) : NSColor.white).withAlphaComponent(0.35).setFill()
        NSBezierPath(ovalIn: NSRect(x: rect.width * 0.45, y: rect.height * 0.2, width: 180, height: 180)).fill()
    }

    private static func framedMini(_ image: NSImage, size: MiniSize) -> NSImage {
        let pad: CGFloat = 18
        let canvas = NSImage(size: NSSize(width: image.size.width + pad * 2, height: image.size.height + pad * 2))
        canvas.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: canvas.size).fill()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 0.28)
        shadow.shadowBlurRadius = size == .small ? 8 : 12
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.set()
        let radius = CGFloat(miniCornerRadius(size: size))
        let rect = NSRect(x: pad, y: pad, width: image.size.width, height: image.size.height)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        NSShadow().set()
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.current?.restoreGraphicsState()
        canvas.unlockFocus()
        return canvas
    }

    private static func drawDesktopWallpaper(in rect: NSRect) {
        for y in 0..<Int(rect.height) {
            let t = CGFloat(y) / rect.height
            let color = NSColor(
                srgbRed: 0.62 + 0.16 * t,
                green: 0.64 + 0.12 * t,
                blue: 0.66 + 0.08 * (1 - t),
                alpha: 1
            )
            color.setFill()
            NSRect(x: 0, y: CGFloat(y), width: rect.width, height: 1).fill()
        }
        NSColor(srgbRed: 0.78, green: 0.74, blue: 0.68, alpha: 0.18).setFill()
        NSBezierPath(ovalIn: NSRect(x: -80, y: 80, width: 520, height: 360)).fill()
        NSColor(srgbRed: 0.42, green: 0.46, blue: 0.50, alpha: 0.12).setFill()
        NSBezierPath(ovalIn: NSRect(x: 640, y: -40, width: 620, height: 420)).fill()
    }

    private static func drawDesktopMenuBar(width: CGFloat, height: CGFloat) {
        NSColor(srgbRed: 0.93, green: 0.92, blue: 0.90, alpha: 0.92).setFill()
        NSRect(x: 0, y: height - 28, width: width, height: 28).fill()
        NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 0.18).setFill()
        NSRect(x: 0, y: height - 28, width: width, height: 1).fill()
        StudioType.draw("Ulm", at: NSPoint(x: 18, y: height - 20), color: NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 1), size: 12, weight: .semibold)
        StudioType.draw("File   Edit   View   Window", at: NSPoint(x: 58, y: height - 20), color: NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 0.72), size: 12, weight: .medium)
        StudioType.draw("9:41", at: NSPoint(x: width - 52, y: height - 20), color: NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 0.8), size: 12, weight: .medium, digits: true)
    }

    private static func drawBlurredWindowCorner() {
        // Soft generic window corner in the lower left. Drawn as offset copies so
        // the snapshot does not depend on Core Image producing a visible bitmap.
        let origin = NSPoint(x: -150, y: -70)
        let size = NSSize(width: 460, height: 300)
        for (dx, dy, alpha) in [
            (0.0, 0.0, 0.22),
            (3.0, 2.0, 0.16),
            (-3.0, -2.0, 0.16),
            (6.0, -3.0, 0.10),
            (-5.0, 4.0, 0.10),
        ] as [(CGFloat, CGFloat, CGFloat)] {
            drawGenericWindow(
                in: NSRect(x: origin.x + dx, y: origin.y + dy, width: size.width, height: size.height),
                alpha: alpha
            )
        }
    }

    private static func drawGenericWindow(in rect: NSRect, alpha: CGFloat) {
        NSColor(srgbRed: 0.90, green: 0.88, blue: 0.84, alpha: alpha).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
        NSColor(srgbRed: 0.72, green: 0.70, blue: 0.66, alpha: alpha).setFill()
        NSRect(x: rect.minX, y: rect.maxY - 28, width: rect.width, height: 28).fill()
        NSColor(srgbRed: 0.48, green: 0.46, blue: 0.43, alpha: alpha).setFill()
        NSBezierPath(ovalIn: NSRect(x: rect.minX + 18, y: rect.maxY - 20, width: 10, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: rect.minX + 34, y: rect.maxY - 20, width: 10, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: rect.minX + 50, y: rect.maxY - 20, width: 10, height: 10)).fill()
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

    static func image(of view: NSView, size: NSSize) throws -> NSImage {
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
