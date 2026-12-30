import AppKit
import UlmCore

/// Captures the real status-item menu on a Mac display. Used by `--menu-screenshot`.
enum MenuBarScreenshot {
    static func captureAll(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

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
        let wait = waitForScroll ? 2.4 : 0.45
        var captured: NSImage?
        var opened = false

        // popUp is modal, so capture and dismiss from a timer that still fires
        // in event-tracking mode while the real NSMenu is on screen.
        let captureTimer = Timer(timeInterval: wait, repeats: false) { _ in
            opened = true
            captured = captureMenuWindow()
            menu.cancelTracking()
        }
        RunLoop.main.add(captureTimer, forMode: .common)
        RunLoop.main.add(captureTimer, forMode: .eventTracking)

        let timeout = Timer(timeInterval: wait + 4, repeats: false) { _ in
            menu.cancelTracking()
            CFRunLoopStop(CFRunLoopGetMain())
        }
        RunLoop.main.add(timeout, forMode: .common)
        RunLoop.main.add(timeout, forMode: .eventTracking)

        DispatchQueue.main.async {
            menu.popUp(positioning: nil, at: NSPoint(x: 12, y: 12), in: window.contentView)
            CFRunLoopStop(CFRunLoopGetMain())
        }
        CFRunLoopRun()
        captureTimer.invalidate()
        timeout.invalidate()
        window.orderOut(nil)
        controller.setEnabled(false)

        guard opened, let image = captured else {
            fputs("menu screenshot failed for \(name): menu window was not captured\n", stderr)
            dumpOnScreenWindows()
            throw SnapshotError.captureFailed
        }
        try writePNG(image, to: directory.appendingPathComponent("menubar-menu-\(name).png"))
    }

    private static func captureMenuWindow() -> NSImage? {
        guard let chosen = frontMenuWindow() else { return nil }
        guard let windowID = chosen[kCGWindowNumber as String] as? CGWindowID else { return nil }
        if let cgImage = CGWindowListCreateImage(.null, .optionIncludingWindow, windowID, [.boundsIgnoreFraming, .bestResolution]) {
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
        if let image = screencaptureWindow(windowID) {
            return image
        }
        if let bounds = chosen[kCGWindowBounds as String] as? [String: Any],
           let image = screencaptureRect(bounds) {
            return image
        }
        return nil
    }

    private static func frontMenuWindow() -> [String: Any]? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        let popupLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let owned = info.filter { entry in
            let owner = entry[kCGWindowOwnerPID as String] as? Int32 ?? 0
            let layer = entry[kCGWindowLayer as String] as? Int ?? 0
            return owner == pid && layer >= popupLevel
        }
        if let first = owned.first {
            return first
        }
        return info.first { entry in
            let owner = entry[kCGWindowOwnerPID as String] as? Int32 ?? 0
            let name = entry[kCGWindowName as String] as? String ?? ""
            let layer = entry[kCGWindowLayer as String] as? Int ?? 0
            return owner == pid && (layer >= popupLevel || name.localizedCaseInsensitiveContains("menu"))
        }
    }

    private static func screencaptureWindow(_ windowID: CGWindowID) -> NSImage? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ulm-menu-\(windowID)-\(UUID().uuidString).png")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-l", String(windowID), url.path]
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: url) }
        guard task.terminationStatus == 0 else { return nil }
        return NSImage(contentsOf: url)
    }

    private static func screencaptureRect(_ bounds: [String: Any]) -> NSImage? {
        guard
            let x = bounds["X"] as? CGFloat,
            let y = bounds["Y"] as? CGFloat,
            let width = bounds["Width"] as? CGFloat,
            let height = bounds["Height"] as? CGFloat,
            width > 1, height > 1
        else {
            return nil
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ulm-menu-rect-\(UUID().uuidString).png")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-R", "\(Int(x)),\(Int(y)),\(Int(width)),\(Int(height))", url.path]
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: url) }
        guard task.terminationStatus == 0 else { return nil }
        return NSImage(contentsOf: url)
    }

    private static func dumpOnScreenWindows() {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            fputs("menu screenshot: no window list\n", stderr)
            return
        }
        for entry in info {
            let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
            let pid = entry[kCGWindowOwnerPID as String] as? Int32 ?? 0
            let layer = entry[kCGWindowLayer as String] as? Int ?? 0
            let name = entry[kCGWindowName as String] as? String ?? ""
            let windowID = entry[kCGWindowNumber as String] as? Int ?? 0
            fputs("window id=\(windowID) pid=\(pid) layer=\(layer) owner=\(owner) name=\(name)\n", stderr)
        }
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
