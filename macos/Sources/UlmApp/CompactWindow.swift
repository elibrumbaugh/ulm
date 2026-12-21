import AppKit
import UlmCore

final class CompactPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class CompactWindowController: NSWindowController, NSWindowDelegate {
    let windowID: CompactWindowID
    unowned let docking: DockingController
    let chrome: CompactChromeView

    init(id: CompactWindowID, chrome: CompactChromeView, docking: DockingController) {
        self.windowID = id
        self.docking = docking
        self.chrome = chrome
        let panel = CompactPanel(
            contentRect: NSRect(x: 0, y: 0, width: 275, height: 116),
            styleMask: id == .playlist ? [.borderless, .resizable] : [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.fullScreenAuxiliary]
        panel.acceptsMouseMovedEvents = true
        panel.contentView = chrome
        panel.delegate = nil
        super.init(window: panel)
        panel.delegate = self
        panel.setAccessibilityRole(.window)
        panel.setAccessibilityTitle(id.rawValue)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func applySize() {
        guard let window else { return }
        let scale = docking.controller.scale
        let size: (width: Double, height: Double)
        switch windowID {
        case .main:
            size = scaledWindowSize(shaded: docking.controller.mainShaded, scale: scale)
        case .equalizer:
            size = scaledWindowSize(shaded: docking.controller.eqShaded, scale: scale)
        case .playlist:
            size = scaledWindowSize(
                shaded: docking.controller.playlistShaded,
                playlistHeight: docking.controller.playlistHeight,
                isPlaylist: true,
                scale: scale
            )
        }
        var frame = window.frame
        let newSize = NSSize(width: size.width, height: size.height)
        frame.origin.y += frame.size.height - newSize.height
        frame.size = newSize
        window.setFrame(frame, display: true)
        chrome.frame = NSRect(origin: .zero, size: newSize)
        chrome.needsDisplay = true
    }

    func windowDidMove(_ notification: Notification) {
        docking.windowMoved(windowID)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard windowID == .playlist else { return sender.frame.size }
        let scale = CGFloat(docking.controller.scale.rawValue)
        let logical = snappedPlaylistHeight(Double(frameSize.height / scale))
        docking.controller.playlistHeight = logical
        return NSSize(width: CompactMetrics.width * Double(scale), height: logical * Double(scale))
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        chrome.needsDisplay = true
        docking.resnap(windowID)
    }
}

final class DockingController {
    let controller: PlayerController
    var windows: [CompactWindowID: CompactWindowController] = [:]
    var links: [DockLink] = []
    private var moving = false
    private var lastOrigins: [CompactWindowID: NSPoint] = [:]

    init(controller: PlayerController) {
        self.controller = controller
    }

    func register(_ window: CompactWindowController) {
        windows[window.windowID] = window
        lastOrigins[window.windowID] = window.window?.frame.origin
    }

    func windowMoved(_ id: CompactWindowID) {
        guard !moving, let moved = windows[id]?.window else { return }
        moving = true
        defer { moving = false }

        let previous = lastOrigins[id] ?? moved.frame.origin
        let dx = moved.frame.origin.x - previous.x
        let dy = moved.frame.origin.y - previous.y

        if id == .main {
            for follower in dockFollowers(of: .main, links: links) where follower != .main {
                if let child = windows[follower]?.window {
                    var frame = child.frame
                    frame.origin.x += dx
                    frame.origin.y += dy
                    child.setFrameOrigin(frame.origin)
                }
            }
        }

        resnap(id)
        for (key, wc) in windows {
            lastOrigins[key] = wc.window?.frame.origin
        }
    }

    func resnap(_ id: CompactWindowID) {
        guard let window = windows[id]?.window else { return }
        let others = windows.compactMap { key, wc -> LogicalRect? in
            guard key != id, let frame = wc.window?.frame else { return nil }
            return LogicalRect(frame)
        }
        let screen = NSScreen.main.map { LogicalRect($0.visibleFrame) }
        let snapped = snapRect(LogicalRect(window.frame), to: others, screen: screen)
        window.setFrameOrigin(NSPoint(x: snapped.x, y: snapped.y))
        rebuildLinks()
    }

    func rebuildLinks() {
        links.removeAll()
        let ids = CompactWindowID.allCases
        for i in 0..<ids.count {
            for j in 0..<ids.count where i != j {
                guard
                    let parent = windows[ids[i]]?.window?.frame,
                    let child = windows[ids[j]]?.window?.frame
                else { continue }
                if let edge = dockEdgeIfSnapped(parent: LogicalRect(parent), child: LogicalRect(child)) {
                    links.append(DockLink(parent: ids[i], child: ids[j], edge: edge))
                }
            }
        }
        refreshDockedEdges()
    }

    func refreshDockedEdges() {
        for (id, wc) in windows {
            let others = windows.compactMap { key, other -> LogicalRect? in
                guard key != id, other.window?.isVisible == true, let frame = other.window?.frame else {
                    return nil
                }
                return LogicalRect(frame)
            }
            if let frame = wc.window?.frame, wc.window?.isVisible == true {
                wc.chrome.docked = dockedEdges(of: LogicalRect(frame), among: others)
            } else {
                wc.chrome.docked = .none
            }
            wc.chrome.needsDisplay = true
        }
    }

    func applyScaleAndShade() {
        for wc in windows.values {
            wc.applySize()
        }
        rebuildLinks()
    }
}

extension LogicalRect {
    init(_ rect: NSRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.size.width, height: rect.size.height)
    }
}
