import AppKit
import UlmCore

/// Mini player chrome. Draws Tile, Deck, and Strip from the active Mini state.
final class MiniPlayerView: NSView {
    unowned let controller: PlayerController
    var art: NSImage?
    var hoverProgress: CGFloat = 0
    var snapshotHover = false
    var pressed: String?
    var hovered: String?
    var onAction: ((String) -> Void)?
    var onExitMini: (() -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?
    private var tracking: NSTrackingArea?
    private var hoverTimer: Timer?
    private var hoverTarget: CGFloat = 0
    private var draggingWindow = false
    private var dragStartMouse = NSPoint.zero
    private var dragStartOrigin = NSPoint.zero

    init(controller: PlayerController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        setHover(true)
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        setHover(false)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let next = hitTarget(convert(event.locationInWindow, from: nil))
        if next != hovered {
            hovered = next
            needsDisplay = true
        }
    }

    func setHover(_ inside: Bool) {
        hoverTarget = inside || snapshotHover ? 1 : 0
        let duration = miniHoverDuration(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if duration == 0 || snapshotHover {
            hoverProgress = hoverTarget
            hoverTimer?.invalidate()
            hoverTimer = nil
            needsDisplay = true
            return
        }
        if hoverTimer == nil {
            hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                self?.stepHover(duration: duration)
            }
        }
    }

    private func stepHover(duration: Double) {
        let step = CGFloat(1.0 / 60.0 / duration)
        if hoverProgress < hoverTarget {
            hoverProgress = min(hoverTarget, hoverProgress + step)
        } else if hoverProgress > hoverTarget {
            hoverProgress = max(hoverTarget, hoverProgress - step)
        }
        needsDisplay = true
        if abs(hoverProgress - hoverTarget) < 0.001 {
            hoverProgress = hoverTarget
            hoverTimer?.invalidate()
            hoverTimer = nil
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let chrome = MiniChrome.resolve(controller: controller)
        chrome.bone.setFill()
        bounds.fill()
        switch controller.mini.layout {
        case .tile:
            drawTile(chrome: chrome)
        case .deck:
            drawDeck(chrome: chrome)
        case .strip:
            drawStrip(chrome: chrome)
        }
        chrome.rim.setStroke()
        let border = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1
        border.stroke()
    }

    private func drawTile(chrome: MiniChrome) {
        MiniArt.draw(art, in: bounds, chrome: chrome)
        let progress = snapshotHover ? 1 : hoverProgress
        guard progress > 0.01 else {
            drawProgressLine(in: NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 2), chrome: chrome, visible: true)
            return
        }
        chrome.overlay.withAlphaComponent(chrome.overlay.alphaComponent * progress).setFill()
        bounds.fill()
        drawTransportCluster(in: bounds, chrome: chrome, playSize: tilePlaySize, alpha: progress)
        drawProgressLine(
            in: NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 2),
            chrome: chrome,
            visible: true
        )
    }

    private var tilePlaySize: CGFloat {
        switch controller.mini.size {
        case .small: return 18
        case .medium: return 24
        case .large: return 32
        }
    }

    private func drawDeck(chrome: MiniChrome) {
        let artSide = bounds.width
        MiniArt.draw(art, in: NSRect(x: 0, y: 0, width: artSide, height: artSide), chrome: chrome)
        chrome.rim.setFill()
        NSRect(x: 0, y: artSide, width: bounds.width, height: 1).fill()
        let strip = NSRect(x: 0, y: artSide + 1, width: bounds.width, height: bounds.height - artSide - 1)
        chrome.recessed.setFill()
        strip.fill()
        let pad: CGFloat = controller.mini.size == .small ? 6 : 8
        let titleSize: CGFloat = controller.mini.size == .large ? 12 : (controller.mini.size == .medium ? 11 : 9)
        let title = StudioType.ellipsize(controller.displayTitle, maxWidth: strip.width - pad * 2, size: titleSize, weight: .medium)
        StudioType.draw(title, at: NSPoint(x: pad, y: strip.minY + pad - 1), color: chrome.ink, size: titleSize, weight: .medium)
        let artist = StudioType.ellipsize(artistLine, maxWidth: strip.width - pad * 2, size: titleSize - 2)
        StudioType.draw(artist, at: NSPoint(x: pad, y: strip.minY + pad + titleSize + 1), color: chrome.muted, size: titleSize - 2)
        let keyH: CGFloat = controller.mini.size == .small ? 16 : 18
        let keyW: CGFloat = controller.mini.size == .small ? 22 : 26
        let keysY = strip.maxY - pad - keyH - 8
        let totalW = keyW * 3 + 8
        let keysX = (bounds.width - totalW) / 2
        drawKey("prev", rect: NSRect(x: keysX, y: keysY, width: keyW, height: keyH), kind: .prev, chrome: chrome, enabled: true)
        drawKey("play", rect: NSRect(x: keysX + keyW + 4, y: keysY, width: keyW, height: keyH), kind: playing ? .pause : .play, chrome: chrome, play: true, enabled: true)
        drawKey("next", rect: NSRect(x: keysX + (keyW + 4) * 2, y: keysY, width: keyW, height: keyH), kind: .next, chrome: chrome, enabled: true)
        drawProgressLine(
            in: NSRect(x: pad, y: strip.maxY - 5, width: strip.width - pad * 2, height: 2),
            chrome: chrome,
            visible: true
        )
    }

    private func drawStrip(chrome: MiniChrome) {
        let artSide = bounds.height
        MiniArt.draw(art, in: NSRect(x: 0, y: 0, width: artSide, height: artSide), chrome: chrome)
        chrome.rim.setFill()
        NSRect(x: artSide, y: 0, width: 1, height: bounds.height).fill()
        let body = NSRect(x: artSide + 1, y: 0, width: bounds.width - artSide - 1, height: bounds.height)
        chrome.bone.setFill()
        body.fill()
        let pad: CGFloat = controller.mini.size == .small ? 6 : 8
        let titleSize: CGFloat = controller.mini.size == .large ? 12 : (controller.mini.size == .medium ? 11 : 9)
        let keysW: CGFloat = controller.mini.size == .small ? 58 : 72
        let textW = body.width - pad * 2 - keysW
        let title = StudioType.ellipsize(controller.displayTitle, maxWidth: textW, size: titleSize, weight: .medium)
        StudioType.draw(title, at: NSPoint(x: body.minX + pad, y: controller.mini.size == .small ? 3 : 5), color: chrome.ink, size: titleSize, weight: .medium)
        if controller.mini.size != .small {
            let artist = StudioType.ellipsize(artistLine, maxWidth: textW, size: titleSize - 2)
            StudioType.draw(artist, at: NSPoint(x: body.minX + pad, y: 5 + titleSize + 1), color: chrome.muted, size: titleSize - 2)
        }
        let keyH: CGFloat = min(16, bounds.height - 10)
        let keyW: CGFloat = controller.mini.size == .small ? 16 : 20
        let keysY = (bounds.height - keyH) / 2 - 1
        let keysX = bounds.maxX - pad - keyW * 3 - 6
        drawKey("prev", rect: NSRect(x: keysX, y: keysY, width: keyW, height: keyH), kind: .prev, chrome: chrome, enabled: true)
        drawKey("play", rect: NSRect(x: keysX + keyW + 3, y: keysY, width: keyW, height: keyH), kind: playing ? .pause : .play, chrome: chrome, play: true, enabled: true)
        drawKey("next", rect: NSRect(x: keysX + (keyW + 3) * 2, y: keysY, width: keyW, height: keyH), kind: .next, chrome: chrome, enabled: true)
        drawProgressLine(
            in: NSRect(x: body.minX + pad, y: bounds.height - 4, width: textW, height: 2),
            chrome: chrome,
            visible: true
        )
    }

    private var playing: Bool {
        if controller.showingCompanion { return controller.companion?.playing == true }
        return controller.engine.state == .playing
    }

    private var artistLine: String {
        if controller.showingCompanion, let companion = controller.companion {
            return companion.artist.isEmpty ? companion.source.label : companion.artist
        }
        return controller.displaySourceLine
    }

    private enum Icon { case prev, play, pause, next }

    private func drawTransportCluster(in rect: NSRect, chrome: MiniChrome, playSize: CGFloat, alpha: CGFloat) {
        let gap: CGFloat = playSize * 0.45
        let side = playSize * 0.78
        let total = side * 2 + playSize + gap * 2
        let x = rect.midX - total / 2
        let y = rect.midY - playSize / 2
        NSGraphicsContext.current?.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(alpha)
        drawOverlayKey("prev", rect: NSRect(x: x, y: y + (playSize - side) / 2, width: side, height: side), kind: .prev, chrome: chrome)
        drawOverlayKey("play", rect: NSRect(x: x + side + gap, y: y, width: playSize, height: playSize), kind: playing ? .pause : .play, chrome: chrome, play: true)
        drawOverlayKey("next", rect: NSRect(x: x + side + gap + playSize + gap, y: y + (playSize - side) / 2, width: side, height: side), kind: .next, chrome: chrome)
        NSGraphicsContext.current?.restoreGraphicsState()
    }

    private func drawOverlayKey(_ id: String, rect: NSRect, kind: Icon, chrome: MiniChrome, play: Bool = false) {
        let enabled = controlEnabled(id)
        var scaled = rect
        if enabled, pressed == id {
            scaled = scaled.insetBy(dx: 0.5, dy: 0.5)
        }
        let bg: NSColor
        let fg: NSColor
        if !enabled {
            bg = chrome.key.withAlphaComponent(0.35)
            fg = chrome.muted
        } else if play {
            bg = pressed == id ? chrome.recessed : chrome.verm
            fg = pressed == id ? chrome.ink : chrome.bone
        } else if pressed == id || hovered == id {
            bg = chrome.key
            fg = chrome.ink
        } else {
            bg = chrome.bone.withAlphaComponent(0.92)
            fg = chrome.ink
        }
        fillRound(scaled, bg, radius: 2.5)
        strokeRound(scaled, play && enabled ? chrome.verm : chrome.rim, radius: 2.5, width: 1)
        drawIcon(kind, in: scaled, color: fg)
    }

    private func drawKey(_ id: String, rect: NSRect, kind: Icon, chrome: MiniChrome, play: Bool = false, enabled: Bool) {
        let on = controlEnabled(id) && enabled
        var scaled = rect
        if on, pressed == id {
            scaled = scaled.insetBy(dx: 0.5, dy: 0.5)
        }
        let bg: NSColor
        let fg: NSColor
        if !on {
            bg = chrome.recessed
            fg = chrome.muted
        } else if play {
            bg = pressed == id ? chrome.recessed : chrome.verm
            fg = pressed == id ? chrome.ink : chrome.bone
        } else if pressed == id {
            bg = chrome.recessed
            fg = chrome.ink
        } else if hovered == id {
            bg = chrome.key
            fg = chrome.ink
        } else {
            bg = chrome.key
            fg = chrome.ink
        }
        fillRound(scaled, bg, radius: 2.5)
        strokeRound(scaled, play && on ? chrome.verm : chrome.rim, radius: 2.5, width: 1)
        drawIcon(kind, in: scaled, color: fg)
    }

    private func drawIcon(_ kind: Icon, in rect: NSRect, color: NSColor) {
        color.setFill()
        let bar: CGFloat = 1.25
        switch kind {
        case .prev:
            NSRect(x: rect.minX + rect.width * 0.28, y: rect.midY - 3.5, width: bar, height: 7).fill()
            triangle(x: rect.midX + 2, cy: rect.midY, dir: -1)
        case .play:
            triangle(x: rect.midX - 2.5, cy: rect.midY, dir: 1)
        case .pause:
            NSRect(x: rect.midX - 4, y: rect.midY - 3.5, width: bar, height: 7).fill()
            NSRect(x: rect.midX + 2.5, y: rect.midY - 3.5, width: bar, height: 7).fill()
        case .next:
            triangle(x: rect.midX - 2, cy: rect.midY, dir: 1)
            NSRect(x: rect.maxX - rect.width * 0.28, y: rect.midY - 3.5, width: bar, height: 7).fill()
        }
    }

    private func triangle(x: CGFloat, cy: CGFloat, dir: CGFloat) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: cy - 3.5))
        path.line(to: NSPoint(x: x + 6 * dir, y: cy))
        path.line(to: NSPoint(x: x, y: cy + 3.5))
        path.close()
        path.fill()
    }

    private func drawProgressLine(in rect: NSRect, chrome: MiniChrome, visible: Bool) {
        guard visible else { return }
        chrome.rim.setFill()
        rect.fill()
        let duration = max(controller.displayDuration ?? 0, 0.001)
        let position = controller.displayPosition ?? 0
        let t = CGFloat(min(max(position / duration, 0), 1))
        let enabled = controller.controlMatrix.seek.enabled
        (enabled ? chrome.verm : chrome.muted).setFill()
        NSRect(x: rect.minX, y: rect.minY, width: rect.width * t, height: rect.height).fill()
    }

    private func controlEnabled(_ id: String) -> Bool {
        let matrix = controller.controlMatrix
        switch id {
        case "prev": return matrix.previous.enabled
        case "play": return matrix.play.enabled || matrix.pause.enabled
        case "next": return matrix.next.enabled
        case "seek": return matrix.seek.enabled
        default: return true
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onExitMini?()
            return
        }
        let pt = convert(event.locationInWindow, from: nil)
        if let id = hitTarget(pt) {
            if !controlEnabled(id) {
                pressed = nil
                needsDisplay = true
                return
            }
            pressed = id
            needsDisplay = true
            if id == "seek" { seek(to: pt) }
            return
        }
        draggingWindow = true
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
    }

    override func mouseDragged(with event: NSEvent) {
        if pressed == "seek", controlEnabled("seek") {
            seek(to: convert(event.locationInWindow, from: nil))
            return
        }
        guard draggingWindow, let window else { return }
        let now = NSEvent.mouseLocation
        var frame = window.frame
        frame.origin = NSPoint(
            x: dragStartOrigin.x + (now.x - dragStartMouse.x),
            y: dragStartOrigin.y + (now.y - dragStartMouse.y)
        )
        window.setFrame(frame, display: true)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            pressed = nil
            draggingWindow = false
            needsDisplay = true
        }
        if draggingWindow {
            onAction?("moved")
            return
        }
        let pt = convert(event.locationInWindow, from: nil)
        guard let id = pressed, hitTarget(pt) == id, controlEnabled(id) else { return }
        switch id {
        case "prev": onAction?("prev")
        case "play": onAction?("play")
        case "next": onAction?("next")
        default: break
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onContextMenu?(event)
    }

    private func hitTarget(_ pt: NSPoint) -> String? {
        switch controller.mini.layout {
        case .tile:
            let progress = snapshotHover ? 1 : hoverProgress
            if progress > 0.4 {
                let playSize = tilePlaySize
                let gap = playSize * 0.45
                let side = playSize * 0.78
                let total = side * 2 + playSize + gap * 2
                let x = bounds.midX - total / 2
                let y = bounds.midY - playSize / 2
                if NSRect(x: x, y: y + (playSize - side) / 2, width: side, height: side).insetBy(dx: -2, dy: -2).contains(pt) {
                    return "prev"
                }
                if NSRect(x: x + side + gap, y: y, width: playSize, height: playSize).insetBy(dx: -2, dy: -2).contains(pt) {
                    return "play"
                }
                if NSRect(x: x + side + gap + playSize + gap, y: y + (playSize - side) / 2, width: side, height: side).insetBy(dx: -2, dy: -2).contains(pt) {
                    return "next"
                }
            }
            if pt.y >= bounds.height - 8 { return "seek" }
            return nil
        case .deck:
            let artSide = bounds.width
            let strip = NSRect(x: 0, y: artSide + 1, width: bounds.width, height: bounds.height - artSide - 1)
            let pad: CGFloat = controller.mini.size == .small ? 6 : 8
            let keyH: CGFloat = controller.mini.size == .small ? 16 : 18
            let keyW: CGFloat = controller.mini.size == .small ? 22 : 26
            let keysY = strip.maxY - pad - keyH - 8
            let totalW = keyW * 3 + 8
            let keysX = (bounds.width - totalW) / 2
            if NSRect(x: keysX, y: keysY, width: keyW, height: keyH).contains(pt) { return "prev" }
            if NSRect(x: keysX + keyW + 4, y: keysY, width: keyW, height: keyH).contains(pt) { return "play" }
            if NSRect(x: keysX + (keyW + 4) * 2, y: keysY, width: keyW, height: keyH).contains(pt) { return "next" }
            if pt.y >= strip.maxY - 10 { return "seek" }
            return nil
        case .strip:
            let pad: CGFloat = controller.mini.size == .small ? 6 : 8
            let keyH: CGFloat = min(16, bounds.height - 10)
            let keyW: CGFloat = controller.mini.size == .small ? 16 : 20
            let keysY = (bounds.height - keyH) / 2 - 1
            let keysX = bounds.maxX - pad - keyW * 3 - 6
            if NSRect(x: keysX, y: keysY, width: keyW, height: keyH).contains(pt) { return "prev" }
            if NSRect(x: keysX + keyW + 3, y: keysY, width: keyW, height: keyH).contains(pt) { return "play" }
            if NSRect(x: keysX + (keyW + 3) * 2, y: keysY, width: keyW, height: keyH).contains(pt) { return "next" }
            if pt.y >= bounds.height - 8, pt.x > bounds.height { return "seek" }
            return nil
        }
    }

    private func seek(to pt: NSPoint) {
        guard controller.controlMatrix.seek.enabled else { return }
        let duration = controller.displayDuration ?? 0
        guard duration > 0 else { return }
        let t: CGFloat
        switch controller.mini.layout {
        case .tile:
            t = min(max(pt.x / max(bounds.width, 1), 0), 1)
        case .deck:
            let pad: CGFloat = controller.mini.size == .small ? 6 : 8
            t = min(max((pt.x - pad) / max(bounds.width - pad * 2, 1), 0), 1)
        case .strip:
            let pad: CGFloat = controller.mini.size == .small ? 6 : 8
            let artSide = bounds.height
            let keysW: CGFloat = controller.mini.size == .small ? 58 : 72
            let textW = bounds.width - artSide - 1 - pad * 2 - keysW
            t = min(max((pt.x - artSide - 1 - pad) / max(textW, 1), 0), 1)
        }
        if controller.showingCompanion {
            controller.seekCompanion(to: duration * Double(t), force: true)
        } else {
            _ = controller.engine.seek(seconds: duration * Double(t))
            controller.refresh()
        }
    }
}
