import AppKit
import UlmCore

/// Captures the real status-item menu on a Mac display. Used by `--menu-screenshot`.
enum MenuBarScreenshot {
    static func captureAll(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let cases: [(String, MenuBarNowPlaying, Bool, NSAppearance.Name)] = [
            ("short-light", sample(title: "Nude", artist: "Radiohead", album: "In Rainbows", playing: true, liked: true), false, .aqua),
            ("short-dark", sample(title: "Nude", artist: "Radiohead", album: "In Rainbows", playing: true, liked: true), false, .darkAqua),
            ("long-light", sample(title: longTitle, artist: longArtist, album: "The Bends Collector Edition", playing: true, liked: false), false, .aqua),
            ("long-dark", sample(title: longTitle, artist: longArtist, album: "The Bends Collector Edition", playing: true, liked: false), false, .darkAqua),
            ("idle-light", idle(), false, .aqua),
            ("idle-dark", idle(), false, .darkAqua),
            ("reduce-motion-long-light", sample(title: longTitle, artist: longArtist, album: "The Bends Collector Edition", playing: false, liked: false), true, .aqua),
        ]

        for item in cases {
            try capture(
                name: item.0,
                nowPlaying: item.1,
                reduceMotion: item.2,
                appearance: item.3,
                directory: directory,
                waitForScroll: item.0.hasPrefix("long-")
            )
        }
    }

    private static let longTitle = "Weird Fishes / Arpeggi (Live at Earls Court, London, 2008 Remaster)"
    private static let longArtist = "Radiohead with a very long credited artist name for the menu"

    private static func sample(
        title: String,
        artist: String,
        album: String,
        playing: Bool,
        liked: Bool
    ) -> MenuBarNowPlaying {
        MenuBarNowPlaying(
            title: title,
            artist: artist,
            sourceLabel: "Spotify",
            album: album,
            artworkPath: nil,
            hasTrack: true,
            playing: playing,
            paused: !playing,
            liked: liked,
            playEnabled: true,
            nextEnabled: true,
            previousEnabled: true,
            likeEnabled: true,
            likeTooltip: nil
        )
    }

    private static func idle() -> MenuBarNowPlaying {
        MenuBarNowPlaying(
            title: "",
            artist: "",
            sourceLabel: "Local",
            album: "",
            artworkPath: nil,
            hasTrack: false,
            playing: false,
            paused: false,
            liked: false,
            playEnabled: true,
            nextEnabled: true,
            previousEnabled: true,
            likeEnabled: false,
            likeTooltip: companionLikeUnavailableTooltip
        )
    }

    private static func capture(
        name: String,
        nowPlaying: MenuBarNowPlaying,
        reduceMotion: Bool,
        appearance: NSAppearance.Name,
        directory: URL,
        waitForScroll: Bool
    ) throws {
        NSApp.appearance = NSAppearance(named: appearance)
        let controller = MenuBarController()
        controller.reduceMotionOverride = reduceMotion
        controller.setEnabled(true)
        controller.sync(nowPlaying: nowPlaying, showTitle: true, style: .artistTitle)

        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 360, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: appearance)
        window.title = "Ulm"
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        let menu = controller.makeMenu()
        // Open the real AppKit menu, then capture its window.
        DispatchQueue.main.async {
            menu.popUp(positioning: nil, at: NSPoint(x: 12, y: 12), in: window.contentView)
        }
        let wait = waitForScroll ? 2.4 : 0.45
        RunLoop.current.run(until: Date().addingTimeInterval(wait))
        guard let image = captureMenuWindow() else {
            menu.cancelTracking()
            window.orderOut(nil)
            throw SnapshotError.captureFailed
        }
        menu.cancelTracking()
        window.orderOut(nil)
        controller.setEnabled(false)
        try writePNG(image, to: directory.appendingPathComponent("menubar-menu-\(name).png"))
    }

    private static func captureMenuWindow() -> NSImage? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let menuWindow = info.first { entry in
            let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
            let layer = entry[kCGWindowLayer as String] as? Int ?? 0
            let name = entry[kCGWindowName as String] as? String ?? ""
            return layer >= NSWindow.Level.popUpMenu.rawValue
                || name.localizedCaseInsensitiveContains("menu")
                || owner == ProcessInfo.processInfo.processName
        }
        // Prefer the frontmost popup-level window owned by this process.
        let owned = info.filter { entry in
            let pid = entry[kCGWindowOwnerPID as String] as? Int32 ?? 0
            let layer = entry[kCGWindowLayer as String] as? Int ?? 0
            return pid == ProcessInfo.processInfo.processIdentifier && layer >= Int(CGWindowLevelForKey(.popUpMenuWindow))
        }
        let chosen = owned.first ?? menuWindow
        guard let windowID = chosen?[kCGWindowNumber as String] as? CGWindowID else { return nil }
        guard let cgImage = CGWindowListCreateImage(.null, .optionIncludingWindow, windowID, [.boundsIgnoreFraming, .bestResolution]) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    private static func writePNG(_ image: NSImage, to url: URL) throws {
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
