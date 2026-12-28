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
        panel.isMovable = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.level = docking.controller.alwaysOnTop ? .floating : .normal
        panel.acceptsMouseMovedEvents = true
        panel.contentView = chrome
        panel.delegate = nil
        super.init(window: panel)
        panel.delegate = self
        panel.setAccessibilityRole(.window)
        panel.setAccessibilityTitle(id.rawValue)
        chrome.onTitleDragBegan = { [weak self] in
            guard let self else { return }
            self.docking.beginDrag(self.windowID)
        }
        chrome.onTitleDragMoved = { [weak self] in
            guard let self else { return }
            self.docking.continueDrag(self.windowID)
        }
        chrome.onTitleDragEnded = { [weak self] in
            guard let self else { return }
            self.docking.endDrag(self.windowID)
        }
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
        if abs(frame.size.width - newSize.width) < 0.5, abs(frame.size.height - newSize.height) < 0.5 {
            chrome.frame = NSRect(origin: .zero, size: newSize)
            return
        }
        frame.origin.y += frame.size.height - newSize.height
        frame.size = newSize
        window.setFrame(frame, display: false)
        chrome.frame = NSRect(origin: .zero, size: newSize)
        chrome.needsDisplay = true
    }

    func drag(with event: NSEvent) {
        docking.beginDrag(windowID)
        window?.performDrag(with: event)
        docking.endDrag(windowID)
    }

    func windowDidMove(_ notification: Notification) {
        docking.windowMoved(windowID)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard windowID == .playlist else { return sender.frame.size }
        let scale = docking.controller.scale.factor
        let logical = snappedPlaylistHeight(Double(frameSize.height) / scale)
        docking.controller.playlistHeight = logical
        return NSSize(
            width: snappedPoint(CompactMetrics.width * scale),
            height: snappedPoint(logical * scale)
        )
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        chrome.needsDisplay = true
        docking.resnap(windowID)
        docking.rebuildChildWindows()
    }
}

final class DockingController {
    let controller: PlayerController
    var windows: [CompactWindowID: CompactWindowController] = [:]
    var links: [DockLink] = []
    private var moving = false
    private var dragging: CompactWindowID?
    private var lastOrigins: [CompactWindowID: NSPoint] = [:]
    private var lastFrames: [CompactWindowID: NSRect] = [:]
    private var lastVisible: [CompactWindowID: Bool] = [:]
    private var dragOffsets: [CompactWindowID: NSPoint] = [:]
    private var dragGroup: [CompactWindowID] = []
    private var dragMouseStart = NSPoint.zero
    private var dragWindowStart = NSPoint.zero

    init(controller: PlayerController) {
        self.controller = controller
    }

    func register(_ window: CompactWindowController) {
        windows[window.windowID] = window
        lastOrigins[window.windowID] = window.window?.frame.origin
        lastFrames[window.windowID] = window.window?.frame
        lastVisible[window.windowID] = window.window?.isVisible ?? false
    }

    func beginDrag(_ id: CompactWindowID) {
        dragging = id
        dragOffsets.removeAll()
        dragGroup = dockedDescendants(of: id)
        detachAllChildren()
        dragMouseStart = NSEvent.mouseLocation
        guard let origin = windows[id]?.window?.frame.origin else { return }
        dragWindowStart = origin
        for follower in dockedDescendants(of: id) {
            if let child = windows[follower]?.window?.frame.origin {
                dragOffsets[follower] = NSPoint(x: child.x - origin.x, y: child.y - origin.y)
            }
        }
        for (key, wc) in windows {
            lastOrigins[key] = wc.window?.frame.origin
        }
    }

    func continueDrag(_ id: CompactWindowID) {
        guard dragging == id, let window = windows[id]?.window else { return }
        let mouse = NSEvent.mouseLocation
        let dx = mouse.x - dragMouseStart.x
        let dy = mouse.y - dragMouseStart.y
        let origin = NSPoint(x: dragWindowStart.x + dx, y: dragWindowStart.y + dy)
        moving = true
        window.setFrameOrigin(origin)
        for (follower, offset) in dragOffsets {
            windows[follower]?.window?.setFrameOrigin(
                NSPoint(x: origin.x + offset.x, y: origin.y + offset.y)
            )
        }
        moving = false
        lastOrigins[id] = origin
    }

    func endDrag(_ id: CompactWindowID) {
        dragging = nil
        dragOffsets.removeAll()
        resnap(id)
        finishDragRestack(id)
        DispatchQueue.main.async { [weak self] in
            self?.finishDragRestack(id)
        }
    }

    private func finishDragRestack(_ id: CompactWindowID) {
        var layout = currentLayout()
        if id == .main, !dragGroup.isEmpty {
            layout = restackVisibleTower(layout, threshold: 10_000)
        } else {
            layout = restackVisibleTower(layout, threshold: CompactMetrics.snapThreshold)
        }
        applyLayout(layout)
        rebuildLinks()
        rebuildChildWindows()
        refreshDockedEdges()
        rememberFrames()
        dragGroup.removeAll()
    }

    func windowMoved(_ id: CompactWindowID) {
        guard !moving, let moved = windows[id]?.window else { return }
        if dragging == id {
            moving = true
            defer { moving = false }
            let origin = moved.frame.origin
            for (follower, offset) in dragOffsets {
                windows[follower]?.window?.setFrameOrigin(
                    NSPoint(x: origin.x + offset.x, y: origin.y + offset.y)
                )
            }
            lastOrigins[id] = origin
            return
        }
        if dragging != nil {
            lastOrigins[id] = moved.frame.origin
            return
        }
        moving = true
        defer { moving = false }

        let previous = lastOrigins[id] ?? moved.frame.origin
        let dx = moved.frame.origin.x - previous.x
        let dy = moved.frame.origin.y - previous.y
        if abs(dx) > 0.01 || abs(dy) > 0.01 {
            for follower in dockFollowers(of: id, links: links) where follower != id {
                if windows[follower]?.window?.parent === moved { continue }
                if let child = windows[follower]?.window {
                    var frame = child.frame
                    frame.origin.x += dx
                    frame.origin.y += dy
                    child.setFrameOrigin(frame.origin)
                }
            }
        }
        for (key, wc) in windows {
            lastOrigins[key] = wc.window?.frame.origin
        }
    }

    func resnap(_ id: CompactWindowID) {
        guard let window = windows[id]?.window else { return }
        let followers = Set(dockFollowers(of: id, links: links))
        let others = windows.compactMap { key, wc -> LogicalRect? in
            guard key != id, !followers.contains(key), wc.window?.isVisible == true, let frame = wc.window?.frame else {
                return nil
            }
            return LogicalRect(frame)
        }
        let screen = NSScreen.main.map { LogicalRect($0.visibleFrame) }
        let snapped = snapRect(LogicalRect(window.frame), to: others, screen: screen)
        let dx = snapped.x - window.frame.origin.x
        let dy = snapped.y - window.frame.origin.y
        window.setFrameOrigin(NSPoint(x: snapped.x, y: snapped.y))
        if abs(dx) > 0.01 || abs(dy) > 0.01 {
            for follower in followers where follower != id {
                if let child = windows[follower]?.window, child.isVisible {
                    var origin = child.frame.origin
                    origin.x += dx
                    origin.y += dy
                    child.setFrameOrigin(origin)
                }
            }
        }
        rebuildLinks()
    }

    func snapFollowers(of id: CompactWindowID) {
        for follower in dockFollowers(of: id, links: links) where follower != id {
            resnap(follower)
        }
    }

    func rebuildLinks() {
        links.removeAll()
        let ids = CompactWindowID.allCases
        for i in 0..<ids.count {
            for j in 0..<ids.count where i != j {
                guard
                    windows[ids[i]]?.window?.isVisible == true,
                    windows[ids[j]]?.window?.isVisible == true,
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
            let next: DockedEdges
            if let frame = wc.window?.frame, wc.window?.isVisible == true {
                next = dockedEdges(of: LogicalRect(frame), among: others)
            } else {
                next = .none
            }
            if wc.chrome.docked != next {
                wc.chrome.docked = next
                wc.chrome.needsDisplay = true
            }
        }
    }

    func applyScaleAndShade() {
        var previous: [CompactWindowID: LogicalRect] = [:]
        for (id, wc) in windows {
            if let frame = wc.window?.frame {
                previous[id] = LogicalRect(frame)
            }
            wc.applySize()
        }
        var layout = currentLayout()
        var resized = false
        for id in CompactWindowID.allCases {
            guard let before = previous[id], let after = layout.frames[id] else { continue }
            if abs(before.height - after.height) > 0.5 || abs(before.width - after.width) > 0.5 {
                resized = true
                layout = restackAfterResize(layout, resized: id, previous: before)
            }
        }
        if resized {
            layout = restackVisibleTower(layout)
        }
        applyLayout(layout)
        rebuildLinks()
        rebuildChildWindows()
        rememberFrames()
    }

    func hide(_ id: CompactWindowID) {
        guard id != .main, let window = windows[id]?.window else { return }
        lastFrames[id] = window.frame
        detachAllChildren()
        window.orderOut(nil)
        var layout = currentLayout()
        layout.visible[id] = false
        layout = restackAfterHide(layout, hidden: id)
        layout = restackVisibleTower(layout)
        applyLayout(layout)
        rebuildLinks()
        rebuildChildWindows()
        rememberFrames()
        syncVisibilityFlags()
    }

    func show(_ id: CompactWindowID) {
        guard let window = windows[id]?.window else { return }
        if let saved = lastFrames[id] {
            window.setFrame(saved, display: false)
        }
        window.orderFront(nil)
        var layout = currentLayout()
        layout.visible[id] = true
        layout = restackAfterShow(layout, shown: id)
        layout = restackVisibleTower(layout)
        applyLayout(layout)
        rebuildLinks()
        rebuildChildWindows()
        rememberFrames()
        syncVisibilityFlags()
    }

    func toggle(_ id: CompactWindowID) {
        guard let window = windows[id]?.window else { return }
        if id == .main {
            if window.isVisible {
                window.orderOut(nil)
            } else {
                window.orderFront(nil)
            }
            return
        }
        if window.isVisible {
            hide(id)
        } else {
            show(id)
        }
    }

    /// Windows docked below `id` in the tower. Ancestors stay put when a child is dragged.
    private func dockedDescendants(of id: CompactWindowID) -> [CompactWindowID] {
        switch id {
        case .main:
            return dockFollowers(of: .main, links: links).filter { $0 != .main }
        case .equalizer:
            let playlistDocked = links.contains {
                ($0.parent == .equalizer && $0.child == .playlist)
                    || ($0.parent == .playlist && $0.child == .equalizer)
            }
            return playlistDocked ? [.playlist] : []
        case .playlist:
            return []
        }
    }

    func rebuildChildWindows() {
        detachAllChildren()
        let visibleLinks = links.filter {
            windows[$0.parent]?.window?.isVisible == true && windows[$0.child]?.window?.isVisible == true
        }
        func dockParent(of id: CompactWindowID) -> CompactWindowID? {
            let candidates: [CompactWindowID] = [.main, .equalizer, .playlist]
            for parent in candidates where parent != id {
                if visibleLinks.contains(where: {
                    ($0.parent == parent && $0.child == id) || ($0.parent == id && $0.child == parent)
                }) {
                    if parent == .main { return .main }
                    if parent == .equalizer && id == .playlist { return .equalizer }
                }
            }
            if id == .playlist,
               visibleLinks.contains(where: {
                   ($0.parent == .equalizer && $0.child == .playlist)
                       || ($0.parent == .playlist && $0.child == .equalizer)
               })
            {
                return .equalizer
            }
            if visibleLinks.contains(where: {
                ($0.parent == .main && $0.child == id) || ($0.parent == id && $0.child == .main)
            }) {
                return .main
            }
            return nil
        }

        for id in [CompactWindowID.equalizer, .playlist] {
            guard
                let parentID = dockParent(of: id),
                let parent = windows[parentID]?.window,
                let child = windows[id]?.window,
                parent.isVisible,
                child.isVisible
            else { continue }
            parent.addChildWindow(child, ordered: .above)
        }
    }

    private func detachChildren(of id: CompactWindowID) {
        guard let window = windows[id]?.window else { return }
        if let parent = window.parent {
            parent.removeChildWindow(window)
        }
        for child in window.childWindows ?? [] {
            window.removeChildWindow(child)
        }
    }

    private func detachAllChildren() {
        for wc in windows.values {
            guard let window = wc.window else { continue }
            if let parent = window.parent {
                parent.removeChildWindow(window)
            }
            for child in window.childWindows ?? [] {
                window.removeChildWindow(child)
            }
        }
    }

    private func currentLayout() -> WindowLayout {
        var frames: [CompactWindowID: LogicalRect] = [:]
        var visible: [CompactWindowID: Bool] = [:]
        for id in CompactWindowID.allCases {
            if let frame = windows[id]?.window?.frame {
                frames[id] = LogicalRect(frame)
            } else if let saved = lastFrames[id] {
                frames[id] = LogicalRect(saved)
            }
            visible[id] = windows[id]?.window?.isVisible ?? false
        }
        return WindowLayout(frames: frames, visible: visible)
    }

    private func applyLayout(_ layout: WindowLayout) {
        moving = true
        defer { moving = false }
        for id in CompactWindowID.allCases {
            guard let rect = layout.frames[id], let window = windows[id]?.window else { continue }
            let frame = NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
            if window.frame != frame {
                window.setFrame(frame, display: false)
            }
        }
    }

    private func rememberFrames() {
        for (id, wc) in windows {
            lastOrigins[id] = wc.window?.frame.origin
            if wc.window?.isVisible == true {
                lastFrames[id] = wc.window?.frame
            }
            lastVisible[id] = wc.window?.isVisible ?? false
        }
    }

    private func syncVisibilityFlags() {
        controller.eqVisible = windows[.equalizer]?.window?.isVisible ?? false
        controller.playlistVisible = windows[.playlist]?.window?.isVisible ?? false
    }
}

extension LogicalRect {
    init(_ rect: NSRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.size.width, height: rect.size.height)
    }
}
