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
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Mini Player")
    }

    override func accessibilityChildren() -> [Any]? {
        let expand = NSAccessibilityElement()
        expand.setAccessibilityRole(.button)
        expand.setAccessibilityLabel("Show full player")
        expand.setAccessibilityParent(self)
        let rect: NSRect
        switch controller.mini.layout {
        case .tile:
            rect = nsRect(miniTileControlRects(size: controller.mini.size).expand)
        case .deck:
            rect = nsRect(miniDeckLayout(size: controller.mini.size).expand)
        case .strip:
            rect = nsRect(miniStripLayout(size: controller.mini.size).expand)
        }
        expand.setAccessibilityFrame(window?.convertToScreen(convert(rect, to: nil)) ?? rect)
        return [expand]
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

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit !== self, hit?.isDescendant(of: self) == true {
            return self
        }
        return hit
    }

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
        toolTip = next == "expand" ? "Show full player" : nil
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
        switch controller.mini.layout {
        case .tile:
            drawTile(chrome: chrome)
        case .deck:
            drawDeck(chrome: chrome)
        case .strip:
            drawStrip(chrome: chrome)
        }
        NSGraphicsContext.current?.restoreGraphicsState()
        if let morphCover, morphCoverOpacity > 0.01 {
            morphCover.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: morphCoverOpacity, respectFlipped: true, hints: nil)
        }
    }

    /// Freeze Tile fades and install hover chrome before an offscreen capture.
    func prepareSnapshot() {
        lastTrackKey = "\(shownTitle)|\(shownArtist)"
        lastArt = art
        trackFade = 1
        lastPlaying = playing
        glyphFade = 1
        if snapshotHover {
            hoverProgress = 1
            hoverSettle = 0
            let chrome = MiniChrome.resolve(controller: controller)
            syncTileGlass(visible: true, chrome: chrome)
            syncTileHoverChrome(progress: 1, chrome: chrome)
        }
        needsDisplay = true
        layoutSubtreeIfNeeded()
    }

    private func noteTrackChange() {
        if controller.snapshotLocked {
            trackFade = 1
            glyphFade = 1
            lastTrackKey = "\(shownTitle)|\(shownArtist)"
            lastPlaying = playing
            return
        }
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
        syncTileGlass(visible: progress > 0.01, chrome: chrome)
        syncTileHoverChrome(progress: progress, chrome: chrome)
        guard progress > 0.01 else { return }
        drawProgressLine(
            in: NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 2),
            chrome: chrome,
            visible: true
        )
    }

    private var tileHoverChrome: MiniTileHoverChrome?

    private func syncTileHoverChrome(progress: CGFloat, chrome: MiniChrome) {
        if tileHoverChrome == nil {
            let overlay = MiniTileHoverChrome(owner: self)
            addSubview(overlay)
            tileHoverChrome = overlay
        }
        tileHoverChrome?.frame = bounds
        tileHoverChrome?.progress = progress
        tileHoverChrome?.settle = hoverSettle
        tileHoverChrome?.chrome = chrome
        tileHoverChrome?.isHidden = progress <= 0.01
        tileHoverChrome?.needsDisplay = true
        if let tileGlass, let tileHoverChrome {
            addSubview(tileGlass, positioned: .below, relativeTo: tileHoverChrome)
            addSubview(tileHoverChrome, positioned: .above, relativeTo: tileGlass)
        }
    }

    fileprivate func drawTileHoverContents(chrome: MiniChrome) {
        let hover = miniTileHoverLayout(size: controller.mini.size)
        drawTileMarquee(
            shownTitle,
            in: nsRect(hover.title),
            size: CGFloat(miniTitlePointSize(size: controller.mini.size)),
            weight: .semibold
        )
        let artist = StudioType.ellipsize(
            shownArtist,
            maxWidth: CGFloat(hover.artist.width),
            size: CGFloat(miniSecondaryPointSize(size: controller.mini.size))
        )
        StudioType.draw(
            artist,
            at: NSPoint(x: CGFloat(hover.artist.x), y: CGFloat(hover.artist.y)),
            color: NSColor.white.withAlphaComponent(0.92),
            size: CGFloat(miniSecondaryPointSize(size: controller.mini.size))
        )
        drawTransportCluster(chrome: chrome, alpha: 1)
    }

    private var tileGlass: NSView?
    private var marqueeOffset: CGFloat = 0
    private var marqueeStarted = Date.distantPast
    private var marqueeTimer: Timer?

    private func syncTileGlass(visible: Bool, chrome: MiniChrome) {
        let layout = miniTileHoverLayout(size: controller.mini.size)
        let frame = nsRect(layout.bar)
        if tileGlass == nil {
            let radius = max(CGFloat(miniCornerRadius(size: controller.mini.size)) - 2, 4)
            let bar = MiniGlass.makeBar(frame: frame, radius: radius, dark: chrome.dark)
            bar.identifier = NSUserInterfaceItemIdentifier("tile-glass")
            addSubview(bar, positioned: .below, relativeTo: nil)
            tileGlass = bar
        }
        tileGlass?.frame = frame
        tileGlass?.isHidden = !visible
        tileGlass?.alphaValue = snapshotHover ? 1 : hoverProgress
        if visible {
            startMarqueeIfNeeded(width: CGFloat(layout.title.width))
        } else {
            marqueeTimer?.invalidate()
            marqueeTimer = nil
            marqueeOffset = 0
        }
        // Keep the glass under the drawn title and keys.
        if let tileGlass {
            addSubview(tileGlass, positioned: .below, relativeTo: nil)
        }
    }

    private func drawTileMarquee(_ text: String, in rect: NSRect, size: CGFloat, weight: NSFont.Weight) {
        let reduce = MotionTokens.reduceMotion
        let full = StudioType.width(text, size: size, weight: weight)
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        if reduce || full <= rect.width {
            let shown = full <= rect.width ? text : StudioType.ellipsize(text, maxWidth: rect.width, size: size, weight: weight)
            StudioType.draw(shown, at: rect.origin, color: .white, size: size, weight: weight)
        } else {
            let gap: CGFloat = 24
            let x = rect.minX - marqueeOffset
            StudioType.draw(text, at: NSPoint(x: x, y: rect.minY), color: .white, size: size, weight: weight)
            StudioType.draw(text, at: NSPoint(x: x + full + gap, y: rect.minY), color: .white, size: size, weight: weight)
            fadeMarqueeEdge(rect)
        }
        NSGraphicsContext.current?.restoreGraphicsState()
    }

    private func fadeMarqueeEdge(_ rect: NSRect) {
        let fade: CGFloat = 10
        for i in 0..<Int(fade) {
            let t = CGFloat(i) / fade
            NSColor.black.withAlphaComponent(0.0).setFill()
            _ = t
        }
        let gradient = NSGradient(colors: [
            NSColor.black.withAlphaComponent(0),
            NSColor.black.withAlphaComponent(0.55),
        ])
        gradient?.draw(
            in: NSRect(x: rect.maxX - fade, y: rect.minY, width: fade, height: rect.height),
            angle: 0
        )
    }

    private func startMarqueeIfNeeded(width: CGFloat) {
        let titleSize = CGFloat(miniTitlePointSize(size: controller.mini.size))
        let full = StudioType.width(shownTitle, size: titleSize, weight: .semibold)
        guard !MotionTokens.reduceMotion, full > width else {
            marqueeOffset = 0
            return
        }
        if marqueeTimer != nil { return }
        marqueeStarted = Date()
        marqueeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let elapsed = Date().timeIntervalSince(self.marqueeStarted)
            if elapsed < 1.2 {
                self.marqueeOffset = 0
            } else {
                let travel = full + 24
                let moving = elapsed - 1.2
                let cycle = Double(travel / 30) + 0.8
                let t = moving.truncatingRemainder(dividingBy: cycle)
                if t > cycle - 0.8 {
                    self.marqueeOffset = travel
                } else {
                    self.marqueeOffset = CGFloat(t) * 30
                }
            }
            self.needsDisplay = true
        }
    }

    private func drawDeck(chrome: MiniChrome) {
        let artSide = bounds.width
        MiniArt.draw(art, in: NSRect(x: 0, y: 0, width: artSide, height: artSide), chrome: chrome)
        chrome.rim.setFill()
        NSRect(x: 0, y: artSide, width: bounds.width, height: 1).fill()
        let layout = miniDeckLayout(size: controller.mini.size)
        let titleSize = CGFloat(miniTitlePointSize(size: controller.mini.size))
        let secondary = CGFloat(miniSecondaryPointSize(size: controller.mini.size))
        if let titleRect = layout.title {
            let title = StudioType.ellipsize(shownTitle, maxWidth: CGFloat(titleRect.width), size: titleSize, weight: .semibold)
            StudioType.draw(title, at: NSPoint(x: CGFloat(titleRect.x), y: CGFloat(titleRect.y)), color: .labelColor, size: titleSize, weight: .semibold)
        }
        if let artistRect = layout.artist {
            let artist = StudioType.ellipsize(shownArtist, maxWidth: CGFloat(artistRect.width), size: secondary)
            StudioType.draw(artist, at: NSPoint(x: CGFloat(artistRect.x), y: CGFloat(artistRect.y)), color: .secondaryLabelColor, size: secondary)
        }
        if let timeRect = layout.time {
            StudioType.drawRight(
                shownTime,
                right: CGFloat(timeRect.maxX),
                y: CGFloat(timeRect.y),
                color: .secondaryLabelColor,
                size: secondary,
                digits: true
            )
        }
        drawKey("prev", rect: nsRect(layout.previous), kind: .prev, chrome: chrome, enabled: true)
        drawKey("play", rect: nsRect(layout.play), kind: playing ? .pause : .play, chrome: chrome, play: true, enabled: true)
        drawKey("next", rect: nsRect(layout.next), kind: .next, chrome: chrome, enabled: true)
        drawKey("expand", rect: nsRect(layout.expand), kind: .expand, chrome: chrome, enabled: true)
        drawProgressLine(in: nsRect(layout.progress), chrome: chrome, visible: true)
    }

    private func drawStrip(chrome: MiniChrome) {
        let artSide = bounds.height
        MiniArt.draw(art, in: NSRect(x: 0, y: 0, width: artSide, height: artSide), chrome: chrome)
        chrome.rim.setFill()
        NSRect(x: artSide, y: 0, width: 1, height: bounds.height).fill()
        let layout = miniStripLayout(size: controller.mini.size)
        let titleSize = CGFloat(miniTitlePointSize(size: controller.mini.size))
        let secondary = CGFloat(miniSecondaryPointSize(size: controller.mini.size))
        let title = StudioType.ellipsize(shownTitle, maxWidth: CGFloat(layout.textWidth), size: titleSize, weight: .semibold)
        StudioType.draw(title, at: NSPoint(x: CGFloat(layout.textX), y: CGFloat(layout.titleY)), color: .labelColor, size: titleSize, weight: .semibold)
        let artist = StudioType.ellipsize(shownArtist, maxWidth: CGFloat(layout.textWidth), size: secondary)
        StudioType.draw(artist, at: NSPoint(x: CGFloat(layout.textX), y: CGFloat(layout.artistY)), color: .secondaryLabelColor, size: secondary)
        StudioType.drawRight(
            shownTime,
            right: CGFloat(layout.time.maxX),
            y: CGFloat(layout.artistY),
            color: .secondaryLabelColor,
            size: secondary,
            digits: true
        )
        drawKey("prev", rect: nsRect(layout.previous), kind: .prev, chrome: chrome, enabled: true)
        drawKey("play", rect: nsRect(layout.play), kind: playing ? .pause : .play, chrome: chrome, play: true, enabled: true)
        drawKey("next", rect: nsRect(layout.next), kind: .next, chrome: chrome, enabled: true)
        drawKey("expand", rect: nsRect(layout.expand), kind: .expand, chrome: chrome, enabled: true)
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

    private var shownTime: String {
        guard let position = controller.displayPosition else { return "0:00" }
        return formatClock(position)
    }

    private func nsRect(_ rect: LogicalRect) -> NSRect {
        NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    private enum Icon { case prev, play, pause, next, expand }

    private func drawTransportCluster(chrome: MiniChrome, alpha: CGFloat) {
        let keys = miniTileControlRects(size: controller.mini.size)
        NSGraphicsContext.current?.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(alpha)
        drawOverlayKey("prev", rect: nsRect(keys.previous), kind: .prev, chrome: chrome)
        drawOverlayKey("play", rect: nsRect(keys.play), kind: playing ? .pause : .play, chrome: chrome, play: true)
        drawOverlayKey("next", rect: nsRect(keys.next), kind: .next, chrome: chrome)
        drawOverlayKey("expand", rect: nsRect(keys.expand), kind: .expand, chrome: chrome)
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
            fg = pressed == id ? chrome.ink : .white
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
            fg = pressed == id ? chrome.ink : .white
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
        let glyph: MiniGlyphKind
        switch kind {
        case .prev: glyph = .previous
        case .play: glyph = .play
        case .pause: glyph = .pause
        case .next: glyph = .next
        case .expand: glyph = .expand
        }
        let backing = Double(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
        let layout = miniGlyphLayout(
            kind: glyph,
            key: LogicalRect(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height)),
            backingScale: backing
        )
        color.setFill()
        color.setStroke()
        for bar in layout.bars {
            NSRect(x: bar.x, y: bar.y, width: bar.width, height: bar.height).fill()
        }
        if let triangle = layout.triangle {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: triangle.baseX, y: triangle.midY - triangle.halfHeight))
            path.line(to: NSPoint(x: triangle.tipX, y: triangle.midY))
            path.line(to: NSPoint(x: triangle.baseX, y: triangle.midY + triangle.halfHeight))
            path.close()
            path.fill()
        }
        if let expand = layout.expand {
            let path = NSBezierPath(rect: NSRect(x: expand.x, y: expand.y, width: expand.width, height: expand.height))
            path.lineWidth = CGFloat(MiniGlyphMetrics.standard.expandStroke)
            path.stroke()
        }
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
        case "expand": return true
        default: return true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2, hitTarget(pt) == nil || hitTarget(pt) == "seek" {
            onExitMini?()
            return
        }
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
            } else if dragMoved {
                onAction?("moved")
            }
            return
        }
        let pt = convert(event.locationInWindow, from: nil)
        guard let id = pressed, hitTarget(pt) == id, controlEnabled(id) else { return }
        switch id {
        case "prev": onAction?("prev")
        case "play": onAction?("play")
        case "next": onAction?("next")
        case "expand": onAction?("expand")
        default: break
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onContextMenu?(event)
    }

    private func hitTarget(_ pt: NSPoint) -> String? {
        let tileVisible = snapshotHover || hoverProgress > 0.4
        switch miniClickRole(
            layout: controller.mini.layout,
            size: controller.mini.size,
            x: Double(pt.x),
            y: Double(pt.y),
            tileControlsVisible: tileVisible
        ) {
        case .background: return nil
        case .seek: return "seek"
        case .previous: return "prev"
        case .play: return "play"
        case .next: return "next"
        case .expand: return "expand"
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

/// Draws Tile hover title, artist, and keys above the glass bar.
final class MiniTileHoverChrome: NSView {
    weak var owner: MiniPlayerView?
    var progress: CGFloat = 0
    var settle: CGFloat = 0
    var chrome: MiniChrome?

    init(owner: MiniPlayerView) {
        self.owner = owner
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard progress > 0.01, let owner, let chrome else { return }
        NSGraphicsContext.current?.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(progress)
        let shift = NSAffineTransform()
        shift.translateX(by: 0, yBy: settle)
        shift.concat()
        let hover = miniTileHoverLayout(size: owner.controller.mini.size)
        let radius = max(CGFloat(miniCornerRadius(size: owner.controller.mini.size)) - 2, 4)
        MiniGlass.hoverFill.setFill()
        NSBezierPath(
            roundedRect: NSRect(x: hover.bar.x, y: hover.bar.y, width: hover.bar.width, height: hover.bar.height),
            xRadius: radius,
            yRadius: radius
        ).fill()
        owner.drawTileHoverContents(chrome: chrome)
        NSGraphicsContext.current?.restoreGraphicsState()
    }
}
