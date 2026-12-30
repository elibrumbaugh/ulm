import AppKit
import UlmCore

final class MiniPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Floating Mini window. Snaps to screen edges and remembers its frame.
final class MiniWindowController: NSWindowController, NSWindowDelegate {
    unowned let player: PlayerController
    let chrome: MiniPlayerView
    var onExitMini: (() -> Void)?
    var onStateChange: (() -> Void)?

    init(player: PlayerController) {
        self.player = player
        chrome = MiniPlayerView(controller: player)
        let size = miniWindowSize(layout: player.mini.layout, size: player.mini.size)
        let panel = MiniPanel(
            contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.contentView = chrome
        chrome.applyCornerMask()
        super.init(window: panel)
        panel.delegate = self
        panel.setAccessibilityRole(.window)
        panel.setAccessibilityTitle("Mini Player")
        chrome.onExitMini = { [weak self] in self?.onExitMini?() }
        chrome.onContextMenu = { [weak self] event in self?.showMenu(event) }
        applyLevelAndSpaces()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func applySize(keepTopLeft: Bool = true) {
        guard let window else { return }
        let size = miniWindowSize(layout: player.mini.layout, size: player.mini.size)
        var frame = window.frame
        let newSize = NSSize(width: size.width, height: size.height)
        if keepTopLeft {
            frame.origin.y += frame.size.height - newSize.height
        }
        frame.size = newSize
        window.setFrame(frame, display: true)
        chrome.frame = NSRect(origin: .zero, size: newSize)
        chrome.applyCornerMask()
        chrome.needsDisplay = true
        window.invalidateShadow()
        persistOrigin()
    }

    func applyLevelAndSpaces() {
        guard let window else { return }
        window.level = player.mini.alwaysOnTop ? .floating : .normal
        if player.mini.allSpaces {
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        }
    }

    func restoreOrPlace() {
        guard let window else { return }
        applySize(keepTopLeft: false)
        if let x = player.mini.originX, let y = player.mini.originY {
            window.setFrameOrigin(NSPoint(x: x, y: y))
        } else if let screen = NSScreen.main?.visibleFrame {
            let size = window.frame.size
            window.setFrameOrigin(
                NSPoint(x: screen.maxX - size.width - 24, y: screen.minY + 24)
            )
        }
        snapToScreen()
        persistOrigin()
    }

    func persistOrigin() {
        guard let origin = window?.frame.origin else { return }
        player.mini.originX = Double(origin.x)
        player.mini.originY = Double(origin.y)
        player.persistMini()
    }

    func snapToScreen() {
        guard let window, let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        let frame = window.frame
        let moving = LogicalRect(
            x: Double(frame.origin.x),
            y: Double(frame.origin.y),
            width: Double(frame.size.width),
            height: Double(frame.size.height)
        )
        let bounds = LogicalRect(
            x: Double(screen.origin.x),
            y: Double(screen.origin.y),
            width: Double(screen.size.width),
            height: Double(screen.size.height)
        )
        let snapped = snapRect(moving, to: [], screen: bounds, threshold: CompactMetrics.snapThreshold)
        window.setFrameOrigin(NSPoint(x: snapped.x, y: snapped.y))
    }

    func windowDidMove(_ notification: Notification) {
        persistOrigin()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        persistOrigin()
    }

    private func showMenu(_ event: NSEvent) {
        let menu = NSMenu()
        let layoutItem = NSMenuItem(title: "Layout", action: nil, keyEquivalent: "")
        let layoutMenu = NSMenu()
        for layout in MiniLayout.allCases {
            let item = NSMenuItem(title: layout.menuTitle, action: #selector(pickLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layout.rawValue
            item.state = player.mini.layout == layout ? .on : .off
            layoutMenu.addItem(item)
        }
        layoutItem.submenu = layoutMenu
        menu.addItem(layoutItem)

        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        for size in MiniSize.allCases {
            let item = NSMenuItem(title: size.menuTitle, action: #selector(pickSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = size.rawValue
            item.state = player.mini.size == size ? .on : .off
            sizeMenu.addItem(item)
        }
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        menu.addItem(NSMenuItem.separator())
        let always = NSMenuItem(title: "Always on Top", action: #selector(toggleAlwaysOnTop), keyEquivalent: "")
        always.target = self
        always.state = player.mini.alwaysOnTop ? .on : .off
        menu.addItem(always)
        let spaces = NSMenuItem(title: "Show on All Spaces", action: #selector(toggleAllSpaces), keyEquivalent: "")
        spaces.target = self
        spaces.state = player.mini.allSpaces ? .on : .off
        menu.addItem(spaces)
        menu.addItem(NSMenuItem.separator())
        let source = NSMenuItem(title: sourceInfoTitle(), action: nil, keyEquivalent: "")
        source.isEnabled = false
        menu.addItem(source)
        menu.addItem(NSMenuItem.separator())
        let full = NSMenuItem(title: "Show Full Player", action: #selector(showFullPlayer), keyEquivalent: "")
        full.target = self
        menu.addItem(full)
        NSMenu.popUpContextMenu(menu, with: event, for: chrome)
    }

    private func sourceInfoTitle() -> String {
        let source = player.sourcePillLabel
        let title = player.displayTitle
        if title.isEmpty { return source }
        return "\(source)  ·  \(title)"
    }

    @objc private func pickLayout(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let layout = MiniLayout(rawValue: raw) else { return }
        player.mini = miniApplyingLayout(player.mini, layout: layout)
        player.persistMini()
        applySize()
        onStateChange?()
    }

    @objc private func pickSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = MiniSize(rawValue: raw) else { return }
        player.mini = miniApplyingSize(player.mini, size: size)
        player.persistMini()
        applySize()
        onStateChange?()
    }

    @objc private func toggleAlwaysOnTop() {
        player.mini.alwaysOnTop.toggle()
        player.persistMini()
        applyLevelAndSpaces()
        onStateChange?()
    }

    @objc private func toggleAllSpaces() {
        player.mini.allSpaces.toggle()
        player.persistMini()
        applyLevelAndSpaces()
        onStateChange?()
    }

    @objc private func showFullPlayer() {
        onExitMini?()
    }
}
