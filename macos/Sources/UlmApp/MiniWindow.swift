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
        let host = MiniGlass.makeHost(
            chrome: chrome,
            size: player.mini.size,
            dark: player.settingsUsesDarkChrome
        )
        panel.contentView = host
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

    let morph = MiniMorph()
    private var presentedSize: MiniSize = .medium

    func applyCornerRadius() {
        chrome.applyCornerMask()
    }

    func applySize(keepTopLeft: Bool = true, animated: Bool = false) {
        guard let window else { return }
        let size = miniWindowSize(layout: player.mini.layout, size: player.mini.size)
        let live = morph.presentationScreenFrame() ?? window.frame
        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? live
        let corner = miniAnchorCorner(window: LogicalRect(live), screen: LogicalRect(screen))
        let target: NSRect
        if keepTopLeft {
            target = miniFrameAnchored(
                window: LogicalRect(live),
                size: size,
                corner: corner
            ).nsRect
        } else {
            var frame = live
            frame.size = NSSize(width: size.width, height: size.height)
            target = frame
        }
        let sizeChanged = abs(live.width - target.width) > 0.5 || abs(live.height - target.height) > 0.5
        let keyboard = MotionTokens.keyboardEvent
        let reduce = MotionTokens.reduceMotion
        // A click or redraw must not hide the panel unless the Mini size actually changed.
        let wantsMotion = animated && sizeChanged && !keyboard && window.isVisible
        chrome.beginLayoutTransition(animated: wantsMotion)
        if !wantsMotion {
            morph.cancel()
            if sizeChanged || !window.isVisible {
                commitMiniFrame(target, front: player.mini.active)
            } else {
                chrome.frame = NSRect(origin: .zero, size: target.size)
                chrome.applyCornerMask()
                chrome.endLayoutTransition()
            }
            presentedSize = player.mini.size
            return
        }

        let outgoing = MiniCapture.image(of: chrome) ?? MiniCapture.image(of: window)
        let startRadius = CGFloat(miniCornerRadius(size: presentedSize))
        window.orderOut(nil)
        window.setFrame(target, display: false)
        chrome.frame = NSRect(origin: .zero, size: target.size)
        chrome.applyCornerMask()
        chrome.needsDisplay = true
        chrome.displayIfNeeded()
        let incoming = MiniCapture.image(of: chrome)
        window.setFrame(live, display: false)
        chrome.frame = NSRect(origin: .zero, size: live.size)

        let duration = MotionTokens.layoutDuration(keyboard: false, reduceMotion: reduce)
        morph.run(
            from: live,
            to: target,
            startRadius: startRadius,
            endRadius: CGFloat(miniCornerRadius(size: player.mini.size)),
            outgoingImage: outgoing,
            incomingImage: incoming,
            duration: duration,
            reduceMotion: reduce,
            reduceTransparency: MotionTokens.reduceTransparency
        ) { [weak self] in
            guard let self, self.player.mini.active else { return }
            let latest = miniWindowSize(layout: self.player.mini.layout, size: self.player.mini.size)
            var settled = target
            settled.size = NSSize(width: latest.width, height: latest.height)
            self.commitMiniFrame(settled, front: true)
            self.presentedSize = self.player.mini.size
        }
    }

    private func commitMiniFrame(_ target: NSRect, front: Bool) {
        guard let window else { return }
        window.setFrame(target, display: true)
        window.contentView?.frame = NSRect(origin: .zero, size: target.size)
        chrome.frame = NSRect(origin: .zero, size: target.size)
        chrome.applyCornerMask()
        chrome.endLayoutTransition()
        chrome.needsDisplay = true
        window.invalidateShadow()
        if front {
            window.makeKeyAndOrderFront(nil)
        }
        persistOrigin()
        presentedSize = player.mini.size
    }

    /// Keep Mini on screen, at its layout size, and in front after a click.
    func keepVisible() {
        guard let window, player.mini.active else { return }
        let size = miniWindowSize(layout: player.mini.layout, size: player.mini.size)
        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? window.frame
        let kept = miniFrameAfterStationaryClick(
            frame: LogicalRect(window.frame),
            layout: player.mini.layout,
            size: player.mini.size,
            screen: LogicalRect(screen)
        )
        if abs(window.frame.width - size.width) > 0.5 || abs(window.frame.height - size.height) > 0.5
            || abs(window.frame.origin.x - kept.x) > 0.5 || abs(window.frame.origin.y - kept.y) > 0.5 {
            window.setFrame(kept.nsRect, display: true)
        }
        chrome.frame = NSRect(origin: .zero, size: NSSize(width: size.width, height: size.height))
        if !window.isVisible || window.isMiniaturized {
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
        applyLevelAndSpaces()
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

    func restoreOrPlace(front: Bool = true) {
        guard let window else { return }
        applySize(keepTopLeft: false)
        if !front {
            window.orderOut(nil)
        }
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
        applySize(animated: true)
        onStateChange?()
    }

    @objc private func pickSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = MiniSize(rawValue: raw) else { return }
        player.mini = miniApplyingSize(player.mini, size: size)
        player.persistMini()
        applySize(animated: true)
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
