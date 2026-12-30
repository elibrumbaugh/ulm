import AppKit
import UlmCore

/// Mini player chrome. Draws Tile, Deck, and Strip from the active Mini state.
final class MiniPlayerView: NSView {
    unowned let controller: PlayerController
    var art: NSImage?
    var hoverProgress: CGFloat = 0
    var snapshotHover = false
    var demoTitle: String?
    var demoArtist: String?
    var morphCover: NSImage?
    var morphCoverOpacity: CGFloat = 0
    var contentOpacity: CGFloat = 1
    var hoverSettle: CGFloat = 0
    var pressScale: CGFloat = 1
    private var hoverIntent: DispatchWorkItem?
    private var lastTrackKey = ""
    private var trackFade: CGFloat = 1
    private var lastArt: NSImage?
    private var glyphFade: CGFloat = 1
    private var lastPlaying = false
    var pressed: String?
    var hovered: String?
    var onAction: ((String) -> Void)?
    var onExitMini: (() -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?
    private var tracking: NSTrackingArea?
    private var hoverTimer: Timer?
    private var hoverTarget: CGFloat = 0
    private var pressTimer: Timer?
    private var glyphInstant = false
    private var lastTrackChangeAt = Date.distantPast
    private var draggingWindow = false
    private var dragMoved = false
    private var dragStartMouse = NSPoint.zero
    private var dragStartOrigin = NSPoint.zero

    init(controller: PlayerController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        applyCornerMask()
    }

    func applyCornerMask() {
        let radius = CGFloat(miniCornerRadius(size: controller.mini.size))
        layer?.cornerRadius = radius
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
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
        hoverIntent?.cancel()
        if snapshotHover {
            hoverProgress = 1
            hoverSettle = 0
            needsDisplay = true
            return
        }
        if inside {
            let work = DispatchWorkItem { [weak self] in
                self?.animateHover(to: 1, duration: MotionTokens.hoverIn, settle: true)
            }
            hoverIntent = work
            DispatchQueue.main.asyncAfter(deadline: .now() + MotionTokens.hoverIntent, execute: work)
        } else {
            animateHover(to: 0, duration: MotionTokens.hoverOut, settle: false)
        }
    }

    private func animateHover(to target: CGFloat, duration: TimeInterval, settle: Bool) {
        hoverTarget = target
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let span = reduce ? MotionTokens.reduceMotionFade : duration
        hoverTimer?.invalidate()
        let start = hoverProgress
        let started = Date()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let t = min(max(Date().timeIntervalSince(started) / span, 0), 1)
            let eased = 1 - pow(1 - t, 3)
            self.hoverProgress = start + (target - start) * CGFloat(eased)
            self.hoverSettle = settle && !reduce ? MotionTokens.hoverSettle * (1 - CGFloat(eased)) : 0
            self.needsDisplay = true
            if t >= 1 {
                self.hoverProgress = target
                self.hoverSettle = 0
                timer.invalidate()
                self.hoverTimer = nil
            }
        }
    }

    func revealTileControls() {
        guard controller.mini.layout == .tile else { return }
        hoverIntent?.cancel()
        animateHover(to: 1, duration: MotionTokens.hoverIn, settle: true)
    }

    func flashKeyboardKey(_ id: String) {
        glyphInstant = true
        pressed = id
        pressScale = MotionTokens.keyPressScale
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, self.pressed == id else { return }
            self.pressed = nil
            self.pressScale = 1
            self.needsDisplay = true
        }
    }

    private func animatePress(to target: CGFloat) {
        pressTimer?.invalidate()
        if MotionTokens.reduceMotion || MotionTokens.keyboardEvent {
            pressScale = target
            needsDisplay = true
            return
        }
        let start = pressScale
        let started = Date()
        pressTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let t = min(Date().timeIntervalSince(started) / MotionTokens.keyPress, 1)
            let eased = 1 - pow(1 - t, 3)
            self.pressScale = start + (target - start) * CGFloat(eased)
            self.needsDisplay = true
            if t >= 1 {
                self.pressScale = target
                timer.invalidate()
                self.pressTimer = nil
            }
        }
    }

    func beginMorphContent(entering: Bool, reduceMotion: Bool, duration: TimeInterval) {
        _ = (entering, reduceMotion, duration)
        morphCover = nil
        morphCoverOpacity = 0
        contentOpacity = 1
        needsDisplay = true
    }

    func endMorphContent() {
        morphCover = nil
        morphCoverOpacity = 0
        contentOpacity = 1
        needsDisplay = true
    }

    func beginLayoutTransition(animated: Bool) {
        _ = animated
        needsDisplay = true
    }

    func endLayoutTransition() {
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        noteTrackChange()
        let chrome = MiniChrome.resolve(controller: controller)
        NSGraphicsContext.current?.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(contentOpacity)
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
        let radius = CGFloat(miniCornerRadius(size: controller.mini.size))
        chrome.rim.setStroke()
        let border = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: radius,
            yRadius: radius
        )
        border.lineWidth = 1
        border.stroke()
        NSGraphicsContext.current?.restoreGraphicsState()
        if let morphCover, morphCoverOpacity > 0.01 {
            morphCover.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: morphCoverOpacity, respectFlipped: true, hints: nil)
        }
    }

    private func noteTrackChange() {
        let key = "\(shownTitle)|\(shownArtist)"
        if key != lastTrackKey {
            let rapid = Date().timeIntervalSince(lastTrackChangeAt) < MotionTokens.trackRapidThreshold
            lastTrackChangeAt = Date()
            lastTrackKey = key
            lastArt = art
            if rapid || MotionTokens.reduceMotion {
                trackFade = 1
            } else {
                trackFade = 0
                let start = Date()
                Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
                    guard let self else { timer.invalidate(); return }
                    let t = min(Date().timeIntervalSince(start) / MotionTokens.trackCrossfade, 1)
                    let eased = 1 - pow(1 - t, 3)
                    self.trackFade = CGFloat(eased)
                    self.needsDisplay = true
                    if t >= 1 { timer.invalidate() }
                }
            }
        }
        if playing != lastPlaying {
            lastPlaying = playing
            if glyphInstant || MotionTokens.reduceMotion {
                glyphFade = 1
                glyphInstant = false
            } else {
                glyphFade = 0
                let start = Date()
                Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
                    guard let self else { timer.invalidate(); return }
                    let t = min(Date().timeIntervalSince(start) / MotionTokens.glyphCrossfade, 1)
                    let eased = 1 - pow(1 - t, 3)
                    self.glyphFade = CGFloat(eased)
                    self.needsDisplay = true
                    if t >= 1 { timer.invalidate() }
                }
            }
        }
    }

    private func drawTile(chrome: MiniChrome) {
        if trackFade < 1, let lastArt {
            MiniArt.draw(lastArt, in: bounds, chrome: chrome, fraction: 1 - trackFade)
        }
        MiniArt.draw(art, in: bounds, chrome: chrome, fraction: trackFade)
        let progress = snapshotHover ? 1 : hoverProgress
        guard progress > 0.01 else { return }
        drawTileScrim(chrome: chrome, alpha: progress)
        NSGraphicsContext.current?.saveGraphicsState()
        let shift = NSAffineTransform()
        shift.translateX(by: 0, yBy: hoverSettle)
        shift.concat()
        drawTransportCluster(chrome: chrome, playSize: tilePlaySize, alpha: progress)
        NSGraphicsContext.current?.restoreGraphicsState()
        drawProgressLine(
            in: NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 2),
            chrome: chrome,
            visible: true
        )
    }

    private func drawTileScrim(chrome: MiniChrome, alpha: CGFloat) {
        let scrimH = bounds.height * 0.40
        let steps = max(Int(scrimH.rounded()), 1)
        let ink = NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 1)
        for i in 0..<steps {
            let t = CGFloat(i) / CGFloat(max(steps - 1, 1))
            ink.withAlphaComponent(0.55 * alpha * t).setFill()
            NSRect(x: 0, y: bounds.height - scrimH + CGFloat(i), width: bounds.width, height: 1.5).fill()
        }
        _ = chrome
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
        let layout = miniDeckLayout(size: controller.mini.size)
        chrome.recessed.setFill()
        nsRect(layout.strip).fill()
        let titleSize: CGFloat = controller.mini.size == .large ? 12 : (controller.mini.size == .medium ? 11 : 9)
        if let titleRect = layout.title {
            let title = StudioType.ellipsize(shownTitle, maxWidth: CGFloat(titleRect.width), size: titleSize, weight: .medium)
            StudioType.draw(title, at: NSPoint(x: CGFloat(titleRect.x), y: CGFloat(titleRect.y)), color: chrome.ink, size: titleSize, weight: .medium)
        }
        if let artistRect = layout.artist {
            let artist = StudioType.ellipsize(shownArtist, maxWidth: CGFloat(artistRect.width), size: titleSize - 2)
            StudioType.draw(artist, at: NSPoint(x: CGFloat(artistRect.x), y: CGFloat(artistRect.y)), color: chrome.muted, size: titleSize - 2)
        }
        drawKey("prev", rect: nsRect(layout.previous), kind: .prev, chrome: chrome, enabled: true)
        drawKey("play", rect: nsRect(layout.play), kind: playing ? .pause : .play, chrome: chrome, play: true, enabled: true)
        drawKey("next", rect: nsRect(layout.next), kind: .next, chrome: chrome, enabled: true)
        drawProgressLine(in: nsRect(layout.progress), chrome: chrome, visible: true)
    }

    private func drawStrip(chrome: MiniChrome) {
        let artSide = bounds.height
        MiniArt.draw(art, in: NSRect(x: 0, y: 0, width: artSide, height: artSide), chrome: chrome)
        chrome.rim.setFill()
        NSRect(x: artSide, y: 0, width: 1, height: bounds.height).fill()
        let body = NSRect(x: artSide + 1, y: 0, width: bounds.width - artSide - 1, height: bounds.height)
        chrome.bone.setFill()
        body.fill()
        let layout = miniStripLayout(size: controller.mini.size)
        let titleSize: CGFloat = controller.mini.size == .large ? 12 : (controller.mini.size == .medium ? 11 : 8)
        let title = StudioType.ellipsize(shownTitle, maxWidth: CGFloat(layout.textWidth), size: titleSize, weight: .medium)
        let titleY: CGFloat = controller.mini.size == .small ? 4 : 5
        StudioType.draw(title, at: NSPoint(x: CGFloat(layout.textX), y: titleY), color: chrome.ink, size: titleSize, weight: .medium)
        if controller.mini.size != .small {
            let artist = StudioType.ellipsize(shownArtist, maxWidth: CGFloat(layout.textWidth), size: max(8, titleSize - 2))
            StudioType.draw(artist, at: NSPoint(x: CGFloat(layout.textX), y: 5 + titleSize + 1), color: chrome.muted, size: max(8, titleSize - 2))
        }
        drawKey("prev", rect: nsRect(layout.previous), kind: .prev, chrome: chrome, enabled: true)
        drawKey("play", rect: nsRect(layout.play), kind: playing ? .pause : .play, chrome: chrome, play: true, enabled: true)
        drawKey("next", rect: nsRect(layout.next), kind: .next, chrome: chrome, enabled: true)
        drawProgressLine(in: nsRect(layout.progress), chrome: chrome, visible: true)
    }

    private var playing: Bool {
        if controller.showingCompanion { return controller.companion?.playing == true }
        return controller.engine.state == .playing
    }

    private var shownTitle: String {
        if let demoTitle, !demoTitle.isEmpty { return demoTitle }
        return controller.displayTitle
    }

    private var shownArtist: String {
        if let demoArtist, !demoArtist.isEmpty { return demoArtist }
        if controller.showingCompanion, let companion = controller.companion {
            return companion.artist.isEmpty ? companion.source.label : companion.artist
        }
        return controller.displaySourceLine
    }

    private func nsRect(_ rect: LogicalRect) -> NSRect {
        NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    private enum Icon { case prev, play, pause, next }

    private func drawTransportCluster(chrome: MiniChrome, playSize: CGFloat, alpha: CGFloat) {
        let gap: CGFloat = playSize * 0.45
        let side = playSize * 0.78
        let total = side * 2 + playSize + gap * 2
        let x = bounds.midX - total / 2
        let y = bounds.height - 10 - playSize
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
            let inset = scaled.width * (1 - pressScale) / 2
            scaled = scaled.insetBy(dx: inset, dy: inset)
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
            bg = NSColor(srgbRed: 235 / 255, green: 225 / 255, blue: 217 / 255, alpha: 1)
            fg = NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 1)
        } else {
            bg = NSColor(srgbRed: 235 / 255, green: 225 / 255, blue: 217 / 255, alpha: 0.94)
            fg = NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 1)
        }
        fillRound(scaled, bg, radius: 2.5)
        strokeRound(scaled, play && enabled ? chrome.verm : chrome.rim, radius: 2.5, width: 1)
        if play {
            drawPlayGlyph(in: scaled, color: fg)
        } else {
            drawIcon(kind, in: scaled, color: fg)
        }
    }

    private func drawKey(_ id: String, rect: NSRect, kind: Icon, chrome: MiniChrome, play: Bool = false, enabled: Bool) {
        let on = controlEnabled(id) && enabled
        var scaled = rect
        if on, pressed == id {
            let inset = scaled.width * (1 - pressScale) / 2
            scaled = scaled.insetBy(dx: inset, dy: inset)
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
        if play {
            drawPlayGlyph(in: scaled, color: fg)
        } else {
            drawIcon(kind, in: scaled, color: fg)
        }
    }

    private func drawPlayGlyph(in rect: NSRect, color: NSColor) {
        let current: Icon = playing ? .pause : .play
        guard glyphFade < 0.999 else {
            drawIcon(current, in: rect, color: color)
            return
        }
        let previous: Icon = playing ? .play : .pause
        NSGraphicsContext.current?.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(1 - glyphFade)
        drawIcon(previous, in: rect, color: color)
        NSGraphicsContext.current?.restoreGraphicsState()
        NSGraphicsContext.current?.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(glyphFade)
        drawIcon(current, in: rect, color: color)
        NSGraphicsContext.current?.restoreGraphicsState()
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
            animatePress(to: MotionTokens.keyPressScale)
            needsDisplay = true
            if id == "seek" { seek(to: pt) }
            return
        }
        draggingWindow = true
        dragMoved = false
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
    }

    override func mouseDragged(with event: NSEvent) {
        if pressed == "seek", controlEnabled("seek") {
            seek(to: convert(event.locationInWindow, from: nil))
            return
        }
        guard draggingWindow, let window else { return }
        dragMoved = true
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
            if pressed != nil {
                animatePress(to: 1)
            }
            pressed = nil
            draggingWindow = false
            needsDisplay = true
        }
        if draggingWindow {
            if !dragMoved, controller.mini.layout == .tile {
                revealTileControls()
            }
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
                let y = bounds.height - 10 - playSize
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
            let layout = miniDeckLayout(size: controller.mini.size)
            if nsRect(layout.previous).contains(pt) { return "prev" }
            if nsRect(layout.play).contains(pt) { return "play" }
            if nsRect(layout.next).contains(pt) { return "next" }
            if pt.y >= CGFloat(layout.progress.y) - 6 { return "seek" }
            return nil
        case .strip:
            let layout = miniStripLayout(size: controller.mini.size)
            if nsRect(layout.previous).contains(pt) { return "prev" }
            if nsRect(layout.play).contains(pt) { return "play" }
            if nsRect(layout.next).contains(pt) { return "next" }
            if pt.y >= bounds.height - 8, pt.x >= CGFloat(layout.progress.x), pt.x <= CGFloat(layout.progress.maxX) {
                return "seek"
            }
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
            let progress = miniDeckLayout(size: controller.mini.size).progress
            t = min(max((Double(pt.x) - progress.x) / max(progress.width, 1), 0), 1)
        case .strip:
            let progress = miniStripLayout(size: controller.mini.size).progress
            t = min(max((Double(pt.x) - progress.x) / max(progress.width, 1), 0), 1)
        }
        if controller.showingCompanion {
            controller.seekCompanion(to: duration * Double(t), force: true)
        } else {
            _ = controller.engine.seek(seconds: duration * Double(t))
            controller.refresh()
        }
    }
}
