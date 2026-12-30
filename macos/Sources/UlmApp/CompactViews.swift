import AppKit
import UlmCore

/// Shared hit-tested compact chrome view.
class CompactChromeView: NSView {
    unowned let controller: PlayerController
    var pressed: String?
    var hovered: String?
    var docked = DockedEdges.none
    var onAction: ((String) -> Void)?
    var onTitleDragBegan: (() -> Void)?
    var onTitleDragMoved: (() -> Void)?
    var onTitleDragEnded: (() -> Void)?
    private var tracking: NSTrackingArea?
    private var titleDragging = false

    init(controller: PlayerController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.minificationFilter = .nearest
        syncBackingScale()
        registerForDraggedTypes([.fileURL])
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncBackingScale()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncBackingScale()
    }

    /// Keep the backing store aligned with the screen. Window zoom is applied
    /// in points; Retina sharpness comes from the window backing scale.
    private func syncBackingScale() {
        layer?.contentsScale = backingScale
    }

    var backingScale: CGFloat {
        window?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor
            ?? 1
    }

    var needsPixelSnap: Bool {
        studio && scaleNeedsBackingSnap(Double(scale))
    }

    func snap(_ value: CGFloat) -> CGFloat {
        needsPixelSnap ? CGFloat(alignedToBacking(Double(value), backingScale: Double(backingScale))) : value
    }

    func snapRect(_ rect: NSRect) -> NSRect {
        guard needsPixelSnap else { return rect }
        let x0 = snap(rect.minX)
        let y0 = snap(rect.minY)
        let x1 = snap(rect.maxX)
        let y1 = snap(rect.maxY)
        let pixel = 1 / max(backingScale, 1)
        return NSRect(
            x: x0,
            y: y0,
            width: max(rect.width > 0 ? pixel : 0, x1 - x0),
            height: max(rect.height > 0 ? pixel : 0, y1 - y0)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var studio: Bool { !controller.palette.isClassic }
    var scale: CGFloat { CGFloat(controller.scale.factor) }

    var logicalSize: NSSize {
        NSSize(width: CompactMetrics.width, height: CompactMetrics.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        if studio {
            ctx.setShouldAntialias(true)
            NSGraphicsContext.current?.shouldAntialias = true
            PixelSnap.with(backing: backingScale, enabled: needsPixelSnap) {
                drawLogical()
            }
        } else if needsClassicNearestBlit {
            drawClassicNearestNeighbor()
        } else {
            ctx.interpolationQuality = .none
            ctx.setShouldAntialias(false)
            ctx.scaleBy(x: scale, y: scale)
            NSGraphicsContext.current?.shouldAntialias = false
            NSGraphicsContext.current?.imageInterpolation = .none
            drawLogical()
        }
        ctx.restoreGState()
    }

    /// Fractional classic zoom cannot land every skin pixel on the backing grid
    /// through a CTM scale, so rasterize at 1× and blit with nearest neighbour.
    var needsClassicNearestBlit: Bool {
        !studio && scaleNeedsBackingSnap(Double(scale))
    }

    func drawClassicNearestNeighbor() {
        let logical = logicalSize
        let pixelsWide = max(Int(logical.width.rounded()), 1)
        let pixelsHigh = max(Int(logical.height.rounded()), 1)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: pixelsWide * 4,
            bitsPerPixel: 32
        ) else {
            drawLogical()
            return
        }
        rep.size = logical
        NSGraphicsContext.saveGraphicsState()
        if let bitmapContext = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = bitmapContext
            bitmapContext.shouldAntialias = false
            bitmapContext.imageInterpolation = .none
            bitmapContext.cgContext.setShouldAntialias(false)
            bitmapContext.cgContext.interpolationQuality = .none
            drawLogical()
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: logical)
        image.addRepresentation(rep)
        image.draw(
            in: bounds,
            from: NSRect(origin: .zero, size: logical),
            operation: .copy,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.none]
        )
    }

    func drawLogical() {}

    func logicalPoint(from event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        return NSPoint(x: p.x / scale, y: p.y / scale)
    }

    func S(_ value: CGFloat) -> CGFloat {
        let scaled = studio ? value * scale : value
        return needsPixelSnap ? snap(scaled) : scaled
    }

    func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        if needsPixelSnap {
            let x0 = snap(x * scale)
            let y0 = snap(y * scale)
            let x1 = snap((x + w) * scale)
            let y1 = snap((y + h) * scale)
            let pixel = 1 / max(backingScale, 1)
            return NSRect(
                x: x0,
                y: y0,
                width: max(w > 0 ? pixel : 0, x1 - x0),
                height: max(h > 0 ? pixel : 0, y1 - y0)
            )
        }
        return NSRect(x: S(x), y: S(y), width: S(w), height: S(h))
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL] ?? []
        controller.openPaths(urls, append: true)
        return !urls.isEmpty
    }

    func hit(_ point: NSPoint, _ rect: NSRect) -> Bool {
        rect.insetBy(dx: -1, dy: -1).contains(point)
    }

    func titleHit(_ point: NSPoint, x: CGFloat, width: CGFloat) -> Bool {
        NSRect(x: x - 3, y: 0, width: width + 6, height: 14).contains(point)
    }

    func beginTitleDrag() {
        titleDragging = true
        onTitleDragBegan?()
    }

    @discardableResult
    func continueTitleDragIfNeeded() -> Bool {
        guard titleDragging else { return false }
        onTitleDragMoved?()
        return true
    }

    @discardableResult
    func endTitleDragIfNeeded() -> Bool {
        guard titleDragging else { return false }
        titleDragging = false
        onTitleDragEnded?()
        return true
    }

    func hairline() -> CGFloat {
        CGFloat(
            backingHairline(
                studio: studio,
                windowScale: Double(scale),
                backingScale: Double(needsPixelSnap ? backingScale : 1)
            )
        )
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        let next = hoverTarget(logicalPoint(from: event))
        if next != hovered {
            hovered = next
            applyTooltip(for: next)
            needsDisplay = true
        } else if next != nil {
            applyTooltip(for: next)
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hovered != nil {
            hovered = nil
            applyTooltip(for: nil)
            needsDisplay = true
        }
    }

    func hoverTarget(_ pt: NSPoint) -> String? { nil }

    func drawChassis(height: CGFloat) {
        let p = controller.palette
        let rect = needsPixelSnap ? bounds : R(0, 0, 275, height)
        fill(rect, p.canvas)
        let color = studio ? p.frame : p.ink
        let w = hairline()
        color.setStroke()
        let path = NSBezierPath()
        path.lineWidth = w
        let inset = w / 2
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            PixelSnap.align(NSPoint(x: x, y: y))
        }
        // Skip the top hairline when docked above; the window above owns the seam.
        if !docked.top {
            path.move(to: pt(rect.minX + inset, rect.minY + inset))
            path.line(to: pt(rect.maxX - inset, rect.minY + inset))
        }
        // Always draw the bottom edge: a docked bottom becomes the single 0.5 pt seam.
        path.move(to: pt(rect.minX + inset, rect.maxY - inset))
        path.line(to: pt(rect.maxX - inset, rect.maxY - inset))
        if !docked.left {
            path.move(to: pt(rect.minX + inset, rect.minY + inset))
            path.line(to: pt(rect.minX + inset, rect.maxY - inset))
        }
        path.move(to: pt(rect.maxX - inset, rect.minY + inset))
        path.line(to: pt(rect.maxX - inset, rect.maxY - inset))
        path.stroke()
        if height > 14 {
            fill(R(1, 14, 273, studio ? 0.5 : 1), p.line)
        }
    }

    func drawStudioTitle(_ wordmark: String, shaded: Bool, grille: Bool = true, mini: Bool = false) {
        let p = controller.palette
        StudioType.draw(wordmark, at: NSPoint(x: S(8), y: S(3)), color: p.tertiary, size: S(8), weight: .medium, tracking: S(1.6))
        if !shaded && grille {
            drawPerforation()
        }
        if mini {
            drawMicroKey("mini", x: 227, label: "▪")
        }
        drawMicroKey("shade", x: 241, label: shaded ? "□" : "—")
        drawMicroKey("close", x: 255, label: "×")
    }

    func drawPerforation() {
        controller.palette.line.setFill()
        for row in 0..<2 {
            for col in 0..<12 {
                let x = S(168 + CGFloat(col) * 3)
                let y = S(4.5 + CGFloat(row) * 3)
                NSBezierPath(ovalIn: snapRect(NSRect(x: x, y: y, width: max(S(1), 1 / max(backingScale, 1)), height: max(S(1), 1 / max(backingScale, 1))))).fill()
            }
        }
    }

    func drawMicroKey(_ id: String, x: CGFloat, label: String) {
        let p = controller.palette
        let rect = R(x, 2.5, 12, 9)
        strokeRound(rect, p.keyLine, radius: S(1.5), width: hairline())
        StudioType.drawCentered(label, in: rect, color: p.ink, size: S(7), weight: .medium)
    }

    func drawTitleKey(_ id: String, x: CGFloat, label: String) {
        if studio {
            drawMicroKey(id, x: x == 236 ? 241 : 255, label: label == "–" ? "—" : label)
        } else {
            drawKey(id, rect: NSRect(x: x, y: 2.5, width: 16, height: 9), label: label, active: false)
        }
    }

    func drawKey(_ id: String, rect: NSRect, label: String, active: Bool, play: Bool = false, enabled: Bool = true) {
        let p = controller.palette
        var scaled = R(rect.minX, rect.minY, rect.width, rect.height)
        let pressedNow = enabled && pressed == id
        let hoveredNow = enabled && hovered == id && !pressedNow
        if pressedNow {
            scaled = scaled.insetBy(dx: hairline(), dy: hairline())
        }
        let radius = studio ? S(2.5) : 0
        let bg: NSColor
        let fg: NSColor
        if !enabled {
            bg = p.panel
            fg = disabledKeyInk(on: p.panel, ink: p.ink)
        } else if play {
            bg = pressedNow ? p.pressed : p.accent
            fg = pressedNow ? p.ink : p.canvas
        } else if pressedNow {
            bg = p.pressed
            fg = p.ink
        } else if active {
            bg = p.ink
            fg = p.canvas
        } else if hoveredNow {
            bg = p.pressed
            fg = p.ink
        } else {
            bg = studio ? p.key : p.panel
            fg = p.ink
        }
        if studio {
            if enabled {
                fillRound(scaled, bg, radius: radius)
                strokeRound(scaled, play ? p.accent : (active ? p.ink : p.keyLine), radius: radius, width: hairline())
            }
            StudioType.drawCentered(label, in: scaled, color: fg, size: S(6.5), weight: .medium, digits: false)
        } else {
            if enabled {
                fill(scaled, bg)
                stroke(scaled, p.ink)
            }
            PixelFont.draw(label, at: NSPoint(x: scaled.minX + 2, y: scaled.minY + 1), color: fg, size: 7)
        }
    }

    /// Disabled labels sit about 38% of the way from the deck toward ink.
    func disabledKeyInk(on background: NSColor, ink: NSColor) -> NSColor {
        let bg = background.usingColorSpace(.sRGB) ?? background
        let fg = ink.usingColorSpace(.sRGB) ?? ink
        let t: CGFloat = 0.38
        return NSColor(
            srgbRed: bg.redComponent + (fg.redComponent - bg.redComponent) * t,
            green: bg.greenComponent + (fg.greenComponent - bg.greenComponent) * t,
            blue: bg.blueComponent + (fg.blueComponent - bg.blueComponent) * t,
            alpha: 1
        )
    }

    func applyTooltip(for id: String?) {
        toolTip = tooltip(for: id)
    }

    func tooltip(for id: String?) -> String? { nil }

    func drawAperture(_ rect: NSRect, radius: CGFloat = 3) {
        let p = controller.palette
        if studio {
            fillRound(rect, p.visBg, radius: S(radius))
            strokeRound(rect, p.frame, radius: S(radius), width: hairline())
            p.line.withAlphaComponent(0.55).setFill()
            fill(NSRect(x: rect.minX + S(2), y: rect.maxY, width: rect.width - S(4), height: hairline()), p.line.withAlphaComponent(0.55))
        } else {
            fill(rect, p.visBg)
            stroke(rect, p.line, width: 1)
        }
    }
}

final class MainPlayerView: CompactChromeView {
    private var peaks = [Float](repeating: 0, count: 24)

    override var logicalSize: NSSize {
        NSSize(
            width: CompactMetrics.width,
            height: controller.mainShaded ? CompactMetrics.shadeHeight : CompactMetrics.height
        )
    }

    override func drawLogical() {
        if studio {
            drawStudio()
        } else {
            drawClassic()
        }
    }

    private func drawStudio() {
        let p = controller.palette
        let model = controller.model
        let shaded = controller.mainShaded
        let height: CGFloat = shaded ? 14 : 116
        drawChassis(height: height)
        drawStudioTitle("ULM", shaded: shaded, mini: true)
        drawSourcePill()

        if shaded {
            let title = StudioType.ellipsize(controller.displayTitle, maxWidth: S(120), size: S(8))
            StudioType.draw(title, at: NSPoint(x: S(92), y: S(2.5)), color: p.ink, size: S(8))
            StudioType.drawRight(timeLabel(model), right: S(236), y: S(2.5), color: p.ink, size: S(8), digits: true)
            return
        }

        let aperture = R(8, 18, 259, 36)
        drawAperture(aperture, radius: 3)
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(roundedRect: aperture.insetBy(dx: S(1), dy: S(1)), xRadius: S(3), yRadius: S(3)).addClip()

        StudioType.draw(timeLabel(model), at: NSPoint(x: S(16), y: S(21)), color: p.visFg, size: S(14), weight: .medium, digits: true)
        let duration = controller.displayDuration.map(formatClock) ?? "—"
        StudioType.draw("/ \(duration)", at: NSPoint(x: S(64), y: S(26)), color: p.tertiary, size: S(8), digits: true)
        drawVisualizer(in: R(16, 38, 92, 12))

        let title = StudioType.ellipsize(controller.displayTitle, maxWidth: S(124), size: S(10), weight: .medium)
        StudioType.draw(title, at: NSPoint(x: S(116), y: S(22)), color: p.visFg, size: S(10), weight: .medium)
        StudioType.draw(controller.displaySourceLine, at: NSPoint(x: S(116), y: S(36)), color: p.tertiary, size: S(7.5), digits: true)
        drawLikeButton()
        NSGraphicsContext.current?.restoreGraphicsState()

        drawSeek(model)

        fill(R(0, 73, 275, 43), p.panel)
        p.line.setFill()
        fill(R(1, 73, 273, 0.5), p.line)

        drawTransport(model)
        drawVolume(model)
        let matrix = controller.controlMatrix
        drawKey("eqwin", rect: NSRect(x: 8, y: 97, width: 32, height: 13), label: "EQ", active: controller.eqVisible && matrix.equalizer.enabled, enabled: matrix.equalizer.enabled)
        drawKey("plwin", rect: NSRect(x: 44, y: 97, width: 32, height: 13), label: "PL", active: controller.playlistVisible)
        drawKey("shuffle", rect: NSRect(x: 80, y: 97, width: 32, height: 13), label: "SHF", active: controller.displayShuffle && matrix.shuffle.enabled, enabled: matrix.shuffle.enabled)
        let rpt = controller.displayRepeatMode == .one ? "R1" : "RPT"
        drawKey("repeat", rect: NSRect(x: 116, y: 97, width: 32, height: 13), label: rpt, active: controller.displayRepeatMode != .off && matrix.repeat.enabled, enabled: matrix.repeat.enabled)
        drawKey("open", rect: NSRect(x: 223, y: 97, width: 44, height: 13), label: "OPEN", active: false)
    }

    private func mainControlEnabled(_ id: String) -> Bool {
        let matrix = controller.controlMatrix
        switch id {
        case "eqwin": return matrix.equalizer.enabled
        case "shuffle": return matrix.shuffle.enabled
        case "repeat": return matrix.repeat.enabled
        case "seek": return matrix.seek.enabled
        case "volume": return matrix.volume.enabled
        case "like": return matrix.like.enabled
        default: return true
        }
    }

    override func tooltip(for id: String?) -> String? {
        guard let id else { return nil }
        let matrix = controller.controlMatrix
        switch id {
        case "eqwin": return matrix.equalizer.tooltip
        case "shuffle": return matrix.shuffle.tooltip
        case "repeat": return matrix.repeat.tooltip
        case "seek": return matrix.seek.tooltip
        case "volume": return matrix.volume.tooltip
        case "like": return matrix.like.tooltip
        default: return nil
        }
    }

    private func drawSourcePill() {
        let p = controller.palette
        let rect = R(40, 2.5, 48, 9)
        strokeRound(rect, hovered == "source" ? p.ink : p.keyLine, radius: S(1.5), width: hairline())
        StudioType.drawCentered(
            controller.sourcePillLabel,
            in: rect,
            color: hovered == "source" ? p.ink : p.muted,
            size: S(6),
            weight: .medium
        )
    }

    private func showSourceMenu() {
        let menu = NSMenu()
        let local = NSMenuItem(title: "LOCAL", action: #selector(pickSource(_:)), keyEquivalent: "")
        local.target = self
        local.representedObject = PreferredCompanionSource.local.rawValue
        local.state = controller.sourcePillLabel == "LOCAL" ? .on : .off
        menu.addItem(local)
        if controller.companionMonitor?.spotifyAvailable == true || controller.companion?.source == .spotify {
            let spotify = NSMenuItem(title: "SPOTIFY", action: #selector(pickSource(_:)), keyEquivalent: "")
            spotify.target = self
            spotify.representedObject = PreferredCompanionSource.spotify.rawValue
            spotify.state = controller.sourcePillLabel == "SPOTIFY" ? .on : .off
            menu.addItem(spotify)
        }
        if controller.companionMonitor?.youtubeAvailable == true || controller.companion?.source == .youtubeMusic || controller.ytmBridge.connected {
            let ytm = NSMenuItem(title: "YTM", action: #selector(pickSource(_:)), keyEquivalent: "")
            ytm.target = self
            ytm.representedObject = PreferredCompanionSource.youtubeMusic.rawValue
            ytm.state = controller.sourcePillLabel == "YTM" ? .on : .off
            menu.addItem(ytm)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: S(40), y: S(14)), in: self)
    }

    @objc private func pickSource(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let source = PreferredCompanionSource(rawValue: raw) else { return }
        controller.preferredSource = source
        if !controller.snapshotLocked {
            UlmPreferences.store.set(source.rawValue, forKey: UlmPreferences.preferredSourceKey)
        }
        controller.companionMonitor?.preferred = source
        controller.refresh()
    }

    private func drawLikeButton() {
        let p = controller.palette
        let rect = R(248, 22, 14, 12)
        let liked = controller.currentLiked
        let enabled = controller.likeEnabled
        let color = liked ? p.accent : (enabled ? p.visFg : p.tertiary)
        color.setStroke()
        color.setFill()
        let path = NSBezierPath()
        // Compact chrome is flipped: minY is the top of the well.
        let top = rect.minY + S(2.2)
        let bottom = rect.maxY - S(1.2)
        path.move(to: NSPoint(x: rect.midX, y: bottom))
        path.curve(
            to: NSPoint(x: rect.minX + S(1.4), y: rect.midY + S(0.4)),
            controlPoint1: NSPoint(x: rect.midX - S(3.4), y: bottom - S(2.2)),
            controlPoint2: NSPoint(x: rect.minX + S(1.4), y: rect.midY + S(2.6))
        )
        path.curve(
            to: NSPoint(x: rect.midX, y: top + S(1.6)),
            controlPoint1: NSPoint(x: rect.minX + S(1.4), y: top + S(0.2)),
            controlPoint2: NSPoint(x: rect.midX - S(2.6), y: top)
        )
        path.curve(
            to: NSPoint(x: rect.maxX - S(1.4), y: rect.midY + S(0.4)),
            controlPoint1: NSPoint(x: rect.midX + S(2.6), y: top),
            controlPoint2: NSPoint(x: rect.maxX - S(1.4), y: top + S(0.2))
        )
        path.curve(
            to: NSPoint(x: rect.midX, y: bottom),
            controlPoint1: NSPoint(x: rect.maxX - S(1.4), y: rect.midY + S(2.6)),
            controlPoint2: NSPoint(x: rect.midX + S(3.4), y: bottom - S(2.2))
        )
        path.lineWidth = max(1, S(1))
        if liked {
            path.fill()
        } else {
            path.stroke()
        }
    }

    private func drawClassic() {
        let p = controller.palette
        let model = controller.model
        let shaded = controller.mainShaded
        let height = shaded ? CompactMetrics.shadeHeight : CompactMetrics.height
        if let sprite = p.mainSprite, !shaded {
            sprite.draw(
                in: NSRect(x: 0, y: 0, width: 275, height: 116),
                from: .zero,
                operation: .copy,
                fraction: 1,
                respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.none]
            )
        }
        fill(NSRect(x: 0, y: 0, width: 275, height: height), p.canvas)
        stroke(NSRect(x: 0, y: 0, width: 275, height: height), p.ink)
        fill(NSRect(x: 1, y: 1, width: 273, height: 13), p.panel)
        PixelFont.draw("ULM", at: NSPoint(x: 6, y: 3), color: p.ink, size: 8)
        drawKey("mini", rect: NSRect(x: 218, y: 2.5, width: 16, height: 9), label: "M", active: false)
        drawTitleKey("shade", x: 236, label: shaded ? "□" : "–")
        drawTitleKey("close", x: 254, label: "×")
        if shaded {
            PixelFont.draw(model.currentTitle, at: NSPoint(x: 36, y: 3), color: p.ink, size: 8)
            PixelFont.draw(timeLabel(model), at: NSPoint(x: 168, y: 3), color: p.ok, size: 8)
            return
        }
        fill(NSRect(x: 8, y: 20, width: 62, height: 16), p.visBg)
        stroke(NSRect(x: 8, y: 20, width: 62, height: 16), p.line)
        PixelFont.draw(timeLabel(model), at: NSPoint(x: 14, y: 23), color: p.ok, size: 9)
        PixelFont.draw(model.currentTitle, at: NSPoint(x: 78, y: 20), color: p.ink, size: 8)
        fill(NSRect(x: 8, y: 42, width: 76, height: 16), p.visBg)
        drawVisualizer(in: NSRect(x: 9, y: 43, width: 74, height: 14))
        drawSeek(model)
        drawTransport(model)
        drawVolume(model)
        let matrix = controller.controlMatrix
        drawKey("eqwin", rect: NSRect(x: 232, y: 80, width: 18, height: 10), label: "EQ", active: controller.eqVisible && matrix.equalizer.enabled, enabled: matrix.equalizer.enabled)
        drawKey("plwin", rect: NSRect(x: 252, y: 80, width: 18, height: 10), label: "PL", active: controller.playlistVisible)
        drawKey("alwaysontop", rect: NSRect(x: 232, y: 92, width: 18, height: 10), label: "A", active: controller.alwaysOnTop)
        drawKey("shuffle", rect: NSRect(x: 8, y: 104, width: 48, height: 10), label: "SHUFFLE", active: controller.displayShuffle && matrix.shuffle.enabled, enabled: matrix.shuffle.enabled)
        drawKey("repeat", rect: NSRect(x: 60, y: 104, width: 44, height: 10), label: "REPEAT", active: controller.displayRepeatMode != .off && matrix.repeat.enabled, enabled: matrix.repeat.enabled)
        drawKey("open", rect: NSRect(x: 108, y: 104, width: 32, height: 10), label: "OPEN", active: false)
    }

    private func timeLabel(_ model: TransportModel) -> String {
        if controller.showingCompanion {
            guard let position = controller.displayPosition else { return "—" }
            if controller.showRemaining, let duration = controller.displayDuration {
                return "−" + formatClock(max(duration - position, 0))
            }
            return formatClock(position)
        }
        if controller.showRemaining, let duration = model.durationSecs {
            return "−" + formatClock(max(duration - model.positionSecs, 0))
        }
        return formatClock(model.positionSecs)
    }

    private func drawVisualizer(in aperture: NSRect) {
        let p = controller.palette
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(rect: aperture).addClip()
        if controller.visMode == .vu {
            drawVuMeter(in: aperture)
        } else if controller.visMode == .oscilloscope {
            let samples = controller.visualizerOscilloscope(count: Int(aperture.width / max(S(1), 1)))
            (studio ? p.visFg : p.ok).setStroke()
            let path = NSBezierPath()
            path.lineWidth = max(1, S(1))
            for (i, sample) in samples.enumerated() {
                let x = aperture.minX + S(CGFloat(i))
                let y = aperture.midY - CGFloat(sample) * aperture.height * 0.4
                if i == 0 { path.move(to: NSPoint(x: x, y: y)) }
                else { path.line(to: NSPoint(x: x, y: y)) }
            }
            path.stroke()
        } else {
            let bars = controller.visualizerSpectrum(bands: studio ? 24 : 18)
            let values = bars.isEmpty ? [Float](repeating: 0.08, count: studio ? 24 : 18) : bars
            let gap = S(1)
            let bw = studio ? S(2) : max(S(2), (aperture.width - gap * CGFloat(values.count - 1)) / CGFloat(values.count))
            for (i, value) in values.enumerated() {
                if studio {
                    peaks[i] = max(value, peaks[i] * 0.92)
                }
                let h = min(aperture.height, max(S(1), CGFloat(value) * aperture.height))
                let x = aperture.minX + CGFloat(i) * (bw + gap)
                if x + bw > aperture.maxX { break }
                fill(NSRect(x: x, y: aperture.maxY - h, width: bw, height: h), studio ? p.visFg : p.ok)
                if studio, peaks[i] > 0.04 {
                    let peakY = aperture.maxY - min(aperture.height, CGFloat(peaks[i]) * aperture.height) - S(2)
                    fill(NSRect(x: x, y: max(aperture.minY, peakY), width: bw, height: S(1)), p.accent)
                }
            }
        }
        NSGraphicsContext.current?.restoreGraphicsState()
    }

    private func drawVuMeter(in aperture: NSRect) {
        let p = controller.palette
        let reading = controller.visualizerVu()
        let rows: [(Float, Float)] = [
            (reading.leftRms, reading.leftPeak),
            (reading.rightRms, reading.rightPeak),
        ]
        let rowH = (aperture.height - S(2)) / 2
        for (index, row) in rows.enumerated() {
            let y = aperture.minY + CGFloat(index) * (rowH + S(2))
            let segments = 16
            let gap = S(1)
            let bw = (aperture.width - gap * CGFloat(segments - 1)) / CGFloat(segments)
            let lit = Int((CGFloat(row.0) * CGFloat(segments)).rounded(.down))
            let peak = Int((CGFloat(row.1) * CGFloat(segments - 1)).rounded())
            for i in 0..<segments {
                let x = aperture.minX + CGFloat(i) * (bw + gap)
                let on = i < lit || i == peak
                let color: NSColor
                if i >= 13 {
                    color = p.accent
                } else if i >= 10 {
                    color = studio ? p.amber : p.ok
                } else {
                    color = studio ? p.visFg : p.ok
                }
                fill(
                    NSRect(x: x, y: y, width: bw, height: max(S(1), rowH)),
                    on ? color : color.withAlphaComponent(0.18)
                )
            }
        }
    }

    private func drawSeek(_ model: TransportModel) {
        let p = controller.palette
        if studio {
            let rail = R(8, 63, 259, 2)
            fill(rail, p.line)
            let duration = max(controller.displayDuration ?? model.durationSecs ?? 0, 0.001)
            let position = controller.displayPosition ?? model.positionSecs
            let t = CGFloat(min(max(position / duration, 0), 1))
            let enabled = controller.companionSeekEnabled
            fill(NSRect(x: rail.minX, y: rail.minY, width: rail.width * t, height: rail.height), enabled ? p.ink : p.muted)
            p.muted.setFill()
            for mark in [0.0, 0.25, 0.5, 0.75, 1.0] {
                let x = rail.minX + rail.width * CGFloat(mark)
                fill(NSRect(x: x, y: rail.maxY + S(1), width: hairline(), height: S(1.5)), p.muted)
            }
            let knob = NSRect(x: rail.minX + (rail.width - S(6)) * t, y: S(60), width: S(6), height: S(10))
            fillRound(knob, p.key, radius: S(1.5))
            strokeRound(knob, p.keyLine, radius: S(1.5), width: hairline())
            fill(NSRect(x: knob.midX - S(0.5), y: knob.minY + S(2), width: S(1), height: S(6)), enabled ? p.accent : p.muted)
            return
        }
        let track = R(8, 66, 259, 3)
        fill(track, p.panel)
        stroke(track, p.line, width: 1)
        let duration = max(controller.displayDuration ?? model.durationSecs ?? 0, 0.001)
        let position = controller.displayPosition ?? model.positionSecs
        let t = CGFloat(min(max(position / duration, 0), 1))
        fill(NSRect(x: track.minX, y: track.minY, width: track.width * t, height: track.height), p.ink)
        fill(NSRect(x: track.minX + (track.width - 7) * t, y: 63, width: 7, height: 9), p.ink)
    }

    private func drawTransport(_ model: TransportModel) {
        transportButton("prev", x: 8, kind: .prev, play: false, active: false)
        transportButton("play", x: 36, kind: .play, play: true, active: model.state == .playing)
        transportButton("pause", x: 64, kind: .pause, play: false, active: model.state == .paused)
        transportButton("stop", x: 92, kind: .stop, play: false, active: false)
        transportButton("next", x: 120, kind: .next, play: false, active: false)
    }

    private enum Icon { case prev, play, pause, stop, next }

    private func transportButton(_ id: String, x: CGFloat, kind: Icon, play: Bool, active: Bool) {
        let p = controller.palette
        let y: CGFloat = studio ? 77 : 80
        var rect = R(x, y, 24, 16)
        let pressedNow = pressed == id
        let hoveredNow = hovered == id && !pressedNow
        if pressedNow {
            rect = rect.insetBy(dx: hairline(), dy: hairline())
        }
        let bg: NSColor
        let ink: NSColor
        if play {
            bg = pressedNow ? p.pressed : p.accent
            ink = pressedNow ? p.ink : .white
        } else if pressedNow {
            bg = p.pressed
            ink = p.ink
        } else if active {
            bg = p.ink
            ink = p.canvas
        } else if hoveredNow {
            bg = p.pressed
            ink = p.ink
        } else {
            bg = studio ? p.key : p.panel
            ink = p.ink
        }
        if studio {
            fillRound(rect, bg, radius: S(2.5))
            strokeRound(rect, play ? p.accent : p.keyLine, radius: S(2.5), width: hairline())
        } else {
            fill(rect, bg)
            stroke(rect, p.ink)
        }
        ink.setFill()
        ink.setStroke()
        if kind == .stop {
            fill(NSRect(x: rect.midX - S(3.5), y: rect.midY - S(3.5), width: S(7), height: S(7)), ink)
            return
        }
        let glyph: MiniGlyphKind
        switch kind {
        case .prev: glyph = .previous
        case .play: glyph = .play
        case .pause: glyph = .pause
        case .next: glyph = .next
        case .stop: return
        }
        let backing = Double(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
        let layout = miniGlyphLayout(
            kind: glyph,
            key: LogicalRect(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height)),
            backingScale: backing
        )
        for bar in layout.bars {
            fill(NSRect(x: bar.x, y: bar.y, width: bar.width, height: bar.height), ink)
        }
        if let triangle = layout.triangle {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: triangle.baseX, y: triangle.midY - triangle.halfHeight))
            path.line(to: NSPoint(x: triangle.tipX, y: triangle.midY))
            path.line(to: NSPoint(x: triangle.baseX, y: triangle.midY + triangle.halfHeight))
            path.close()
            path.fill()
        }
    }

    private func drawVolume(_ model: TransportModel) {
        let p = controller.palette
        let volume = controller.displayVolume
        let enabled = controller.companionVolumeEnabled
        if studio {
            StudioType.draw("VOL", at: NSPoint(x: S(156), y: S(76)), color: p.muted, size: S(6.5), weight: .medium, tracking: S(0.6))
            let pct = "\(Int((volume * 100).rounded()))%"
            StudioType.drawRight(pct, right: S(267), y: S(76), color: p.muted, size: S(6.5), digits: true)
            let rail = R(156, 88, 111, 2)
            fill(rail, p.line)
            fill(NSRect(x: rail.minX, y: rail.minY, width: rail.width * CGFloat(volume), height: rail.height), enabled ? p.ink : p.muted)
            let knob = NSRect(x: rail.minX + (rail.width - S(5)) * CGFloat(volume), y: S(84.5), width: S(5), height: S(9))
            fillRound(knob, p.key, radius: S(1.5))
            strokeRound(knob, p.keyLine, radius: S(1.5), width: hairline())
            fill(NSRect(x: knob.midX - S(0.5), y: knob.minY + S(2), width: S(1), height: S(5)), enabled ? p.ink : p.muted)
            return
        }
        PixelFont.draw("VOL", at: NSPoint(x: 154, y: 78), color: p.muted, size: 7)
        let track = R(154, 90, 70, 2)
        fill(track, p.line)
        fill(NSRect(x: track.minX, y: track.minY, width: track.width * CGFloat(volume), height: track.height), enabled ? p.ink : p.muted)
        fill(NSRect(x: track.minX + (track.width - 7) * CGFloat(volume), y: 87, width: 7, height: 8), enabled ? p.ink : p.muted)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pt.y <= 14 {
            if studio, titleHit(pt, x: 227, width: 12) { onAction?("mini"); return }
            if !studio, titleHit(pt, x: 218, width: 16) { onAction?("mini"); return }
            if titleHit(pt, x: studio ? 241 : 236, width: studio ? 12 : 16) { onAction?("shade"); return }
            if titleHit(pt, x: studio ? 255 : 254, width: studio ? 12 : 16) { onAction?("close"); return }
            if studio, hit(pt, NSRect(x: 40, y: 2.5, width: 48, height: 9)) {
                showSourceMenu()
                return
            }
            if studio, controller.mainShaded, pt.x >= 92, pt.x <= 220 {
                onAction?("focus")
                return
            }
            beginTitleDrag()
            return
        }
        if controller.mainShaded { return }
        let target = hitTarget(pt)
        if let target, !mainControlEnabled(target) {
            pressed = nil
            needsDisplay = true
            return
        }
        pressed = target
        needsDisplay = true
        if pressed == "seek", controller.companionSeekEnabled {
            if controller.showingCompanion { controller.beginCompanionSeekDrag() }
            seek(to: pt)
        } else if pressed == "volume", controller.companionVolumeEnabled {
            if controller.showingCompanion { controller.beginCompanionVolumeDrag() }
            volume(to: pt)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if continueTitleDragIfNeeded() { return }
        let pt = logicalPoint(from: event)
        if pressed == "seek", controller.companionSeekEnabled { seek(to: pt) }
        if pressed == "volume", controller.companionVolumeEnabled { volume(to: pt) }
    }

    override func mouseUp(with event: NSEvent) {
        if endTitleDragIfNeeded() { return }
        if pressed == "seek", controller.showingCompanion {
            controller.endCompanionSeekDrag()
        }
        if pressed == "volume", controller.showingCompanion {
            controller.endCompanionVolumeDrag()
        }
        let pt = logicalPoint(from: event)
        defer { pressed = nil; needsDisplay = true }
        guard let id = pressed ?? hitTarget(pt) else { return }
        let matrix = controller.controlMatrix
        switch id {
        case "time":
            controller.showRemaining.toggle()
            controller.refresh()
        case "vis":
            controller.visMode.cycle()
            controller.refresh()
        case "title":
            onAction?("focus")
        case "like":
            if matrix.like.enabled { onAction?("like") }
        case "source":
            onAction?("source")
        case "eqwin":
            if matrix.equalizer.enabled { onAction?("eqwin") }
        case "shuffle":
            if matrix.shuffle.enabled { onAction?("shuffle") }
        case "repeat":
            if matrix.repeat.enabled { onAction?("repeat") }
        case "seek", "volume", "shade", "close":
            break
        default:
            onAction?(id)
        }
    }

    override func hoverTarget(_ pt: NSPoint) -> String? {
        hitTarget(pt)
    }

    private func hitTarget(_ pt: NSPoint) -> String? {
        if studio {
            if hit(pt, NSRect(x: 40, y: 2.5, width: 48, height: 9)) { return "source" }
            if hit(pt, NSRect(x: 8, y: 18, width: 108, height: 36)) { return pt.y < 36 ? "time" : "vis" }
            if hit(pt, NSRect(x: 248, y: 22, width: 14, height: 12)) { return "like" }
            if hit(pt, NSRect(x: 116, y: 20, width: 128, height: 16)) { return "title" }
            if hit(pt, NSRect(x: 8, y: 58, width: 259, height: 12)) { return "seek" }
            if hit(pt, NSRect(x: 8, y: 77, width: 24, height: 16)) { return "prev" }
            if hit(pt, NSRect(x: 36, y: 77, width: 24, height: 16)) { return "play" }
            if hit(pt, NSRect(x: 64, y: 77, width: 24, height: 16)) { return "pause" }
            if hit(pt, NSRect(x: 92, y: 77, width: 24, height: 16)) { return "stop" }
            if hit(pt, NSRect(x: 120, y: 77, width: 24, height: 16)) { return "next" }
            if hit(pt, NSRect(x: 156, y: 76, width: 111, height: 18)) { return "volume" }
            if hit(pt, NSRect(x: 8, y: 97, width: 32, height: 13)) { return "eqwin" }
            if hit(pt, NSRect(x: 44, y: 97, width: 32, height: 13)) { return "plwin" }
            if hit(pt, NSRect(x: 80, y: 97, width: 32, height: 13)) { return "shuffle" }
            if hit(pt, NSRect(x: 116, y: 97, width: 32, height: 13)) { return "repeat" }
            if hit(pt, NSRect(x: 223, y: 97, width: 44, height: 13)) { return "open" }
            return nil
        }
        if hit(pt, NSRect(x: 8, y: 20, width: 62, height: 16)) { return "time" }
        if hit(pt, NSRect(x: 8, y: 42, width: 76, height: 16)) { return "vis" }
        if hit(pt, NSRect(x: 8, y: 62, width: 259, height: 12)) { return "seek" }
        if hit(pt, NSRect(x: 8, y: 80, width: 24, height: 16)) { return "prev" }
        if hit(pt, NSRect(x: 36, y: 80, width: 24, height: 16)) { return "play" }
        if hit(pt, NSRect(x: 64, y: 80, width: 24, height: 16)) { return "pause" }
        if hit(pt, NSRect(x: 92, y: 80, width: 24, height: 16)) { return "stop" }
        if hit(pt, NSRect(x: 120, y: 80, width: 24, height: 16)) { return "next" }
        if hit(pt, NSRect(x: 154, y: 84, width: 70, height: 14)) { return "volume" }
        if hit(pt, NSRect(x: 232, y: 80, width: 18, height: 10)) { return "eqwin" }
        if hit(pt, NSRect(x: 252, y: 80, width: 18, height: 10)) { return "plwin" }
        if hit(pt, NSRect(x: 232, y: 92, width: 18, height: 10)) { return "alwaysontop" }
        if hit(pt, NSRect(x: 8, y: 104, width: 48, height: 10)) { return "shuffle" }
        if hit(pt, NSRect(x: 60, y: 104, width: 44, height: 10)) { return "repeat" }
        if hit(pt, NSRect(x: 108, y: 104, width: 32, height: 10)) { return "open" }
        return nil
    }

    private func seek(to pt: NSPoint) {
        let t = min(max((pt.x - 8) / 259, 0), 1)
        if controller.showingCompanion, let duration = controller.displayDuration, duration > 0 {
            controller.seekCompanion(to: duration * Double(t), force: false)
            return
        }
        let duration = controller.engine.durationSecs
        if duration > 0 {
            _ = controller.engine.seek(seconds: duration * Double(t))
            controller.refresh()
        }
    }

    private func volume(to pt: NSPoint) {
        let x: CGFloat = studio ? 156 : 154
        let width: CGFloat = studio ? 111 : 70
        let t = min(max((pt.x - x) / width, 0), 1)
        if controller.showingCompanion {
            controller.setCompanionVolume(Double(t), force: false)
            return
        }
        controller.engine.volume = Float(t)
        controller.refresh()
    }
}

final class EqualizerView: CompactChromeView {
    private let labels = ["PRE", "60", "170", "310", "600", "1k", "3k", "6k", "12k", "14k", "16k"]
    private let presets = ["Flat", "Rock", "Pop", "Jazz", "Classical", "Bass", "Treble", "Vocal", "Electronic", "Acoustic"]

    override var logicalSize: NSSize {
        NSSize(width: CompactMetrics.width, height: controller.eqShaded ? CompactMetrics.shadeHeight : CompactMetrics.height)
    }

    override func drawLogical() {
        let p = controller.palette
        let shaded = controller.eqShaded
        let height = shaded ? CompactMetrics.shadeHeight : CompactMetrics.height
        if let sprite = p.eqSprite, !shaded, !studio {
            sprite.draw(in: NSRect(x: 0, y: 0, width: 275, height: 116), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        }
        drawChassis(height: height)
        if studio {
            drawStudioTitle("EQUALIZER", shaded: shaded, grille: false)
        } else {
            PixelFont.draw("EQUALIZER", at: NSPoint(x: 6, y: 3), color: p.ink, size: 8)
            drawTitleKey("shade", x: 236, label: shaded ? "□" : "–")
            drawTitleKey("close", x: 254, label: "×")
        }
        let eqState = companionEqState(showingCompanion: controller.showingCompanion)
        drawKey("eqon", rect: NSRect(x: 148, y: 2.5, width: 22, height: 9), label: "ON", active: controller.engine.eqEnabled && eqState.slidersEnabled)
        drawKey("preset", rect: NSRect(x: 174, y: 2.5, width: 42, height: 9), label: "PRESET", active: false)
        if shaded { return }

        var values = [controller.engine.preampDb]
        for i in 0..<10 { values.append(controller.engine.eqBand(i)) }
        let dimmed = !eqState.slidersEnabled
        if dimmed {
            NSGraphicsContext.current?.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(0.38)
        }
        if studio {
            StudioType.draw("+12", at: NSPoint(x: S(6), y: S(20)), color: p.tertiary, size: S(6), digits: true)
            StudioType.draw("0", at: NSPoint(x: S(10), y: S(50)), color: p.tertiary, size: S(6), digits: true)
            StudioType.draw("-12", at: NSPoint(x: S(6), y: S(80)), color: p.tertiary, size: S(6), digits: true)
        }
        p.line.setFill()
        fill(R(studio ? 28 : 12, 54, studio ? 239 : 252, studio ? 0.5 : 1), p.line)
        drawCurve(values)
        for (i, label) in labels.enumerated() {
            let x = CGFloat((studio ? 28 : 10) + i * (studio ? 21 : 24))
            drawSlider(x: x, db: values[i], preamp: i == 0)
            if studio {
                StudioType.drawCentered(label, in: R(x - 4, 96, 22, 12), color: p.muted, size: S(7), digits: true)
            } else {
                PixelFont.draw(label, at: NSPoint(x: x, y: 97), color: p.muted, size: 6)
            }
        }
        if dimmed {
            NSGraphicsContext.current?.restoreGraphicsState()
        }
        if let indicator = eqState.indicator {
            if studio {
                StudioType.drawCentered(
                    indicator,
                    in: R(28, 16, 239, 10),
                    color: p.muted,
                    size: S(7),
                    weight: .medium
                )
            } else {
                PixelFont.draw(indicator, at: NSPoint(x: 78, y: 18), color: p.muted, size: 7)
            }
        }
    }

    private func drawSlider(x: CGFloat, db: Float, preamp: Bool) {
        let p = controller.palette
        let track = R(x + 6, 22, 2, 64)
        fill(track, p.panel)
        stroke(track, p.line, width: hairline())
        for tick in 0...4 {
            p.line.setFill()
            fill(R(x + 3, 22 + CGFloat(tick) * 16, 8, studio ? 0.5 : 1), p.line)
        }
        let t = CGFloat((db + 12) / 24).clamped(to: 0...1)
        let knob = R(x, 22 + (1 - t) * 56, 14, 8)
        if studio {
            fillRound(knob, p.key, radius: S(2))
            strokeRound(knob, p.keyLine, radius: S(2), width: hairline())
            fill(NSRect(x: knob.minX + S(2), y: knob.midY - S(0.6), width: S(10), height: S(1.25)), preamp ? p.accent : p.ink)
        } else {
            fill(knob, p.ink)
        }
    }

    private func drawCurve(_ values: [Float]) {
        let p = controller.palette
        (studio ? p.accent : p.ok).setStroke()
        let path = NSBezierPath()
        path.lineWidth = studio ? S(1) : 1
        for i in 1..<values.count {
            let x = S(CGFloat((studio ? 28 : 10) + i * (studio ? 21 : 24)) + 7)
            let t = CGFloat((values[i] + 12) / 24).clamped(to: 0...1)
            let y = S(22 + (1 - t) * 56 + 4)
            if i == 1 { path.move(to: NSPoint(x: x, y: y)) }
            else { path.line(to: NSPoint(x: x, y: y)) }
        }
        path.stroke()
    }

    override func hoverTarget(_ pt: NSPoint) -> String? {
        if hit(pt, NSRect(x: 148, y: 2.5, width: 22, height: 9)) { return "eqon" }
        if hit(pt, NSRect(x: 174, y: 2.5, width: 42, height: 9)) { return "preset" }
        if hit(pt, NSRect(x: studio ? 241 : 236, y: 2.5, width: studio ? 12 : 16, height: 9)) { return "shade" }
        if hit(pt, NSRect(x: studio ? 255 : 254, y: 2.5, width: studio ? 12 : 16, height: 9)) { return "close" }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        let eqState = companionEqState(showingCompanion: controller.showingCompanion)
        if pt.y <= 14 {
            if eqState.slidersEnabled, hit(pt, NSRect(x: 148, y: 2.5, width: 22, height: 9)) { onAction?("eqon"); return }
            if eqState.slidersEnabled, hit(pt, NSRect(x: 174, y: 2.5, width: 42, height: 9)) { showPresets(); return }
            if titleHit(pt, x: studio ? 241 : 236, width: studio ? 12 : 16) { onAction?("shade"); return }
            if titleHit(pt, x: studio ? 255 : 254, width: studio ? 12 : 16) { onAction?("close"); return }
            beginTitleDrag()
            return
        }
        if controller.eqShaded { return }
        if !eqState.slidersEnabled { return }
        applySlider(pt)
    }

    override func mouseDragged(with event: NSEvent) {
        if continueTitleDragIfNeeded() { return }
        applySlider(logicalPoint(from: event))
    }

    override func mouseUp(with event: NSEvent) {
        if endTitleDragIfNeeded() { return }
        super.mouseUp(with: event)
    }

    private func applySlider(_ pt: NSPoint) {
        guard pt.y >= 22, pt.y <= 90 else { return }
        for i in 0..<11 {
            let x = CGFloat((studio ? 28 : 10) + i * (studio ? 21 : 24))
            if pt.x >= x - 2, pt.x <= x + 16 {
                let t = 1 - min(max((pt.y - 22) / 64, 0), 1)
                let db = Float(t * 24 - 12)
                if i == 0 { controller.engine.preampDb = db }
                else { controller.engine.setEqBand(i - 1, db: db) }
                controller.refresh()
                return
            }
        }
    }

    private func showPresets() {
        let menu = NSMenu()
        for name in presets {
            let item = NSMenuItem(title: name, action: #selector(pickPreset(_:)), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: S(174), y: S(14)), in: self)
    }

    @objc private func pickPreset(_ sender: NSMenuItem) {
        _ = controller.engine.applyPreset(sender.title)
        controller.refresh()
    }
}

final class PlaylistView: CompactChromeView {
    override var logicalSize: NSSize {
        NSSize(width: CompactMetrics.width, height: controller.playlistShaded ? CompactMetrics.shadeHeight : controller.playlistHeight)
    }

    override func drawLogical() {
        let p = controller.palette
        let model = controller.model
        let shaded = controller.playlistShaded
        let height = shaded ? CompactMetrics.shadeHeight : controller.playlistHeight
        drawChassis(height: height)
        let showingQueue = controller.showingCompanionQueue && controller.companionPlaylistPane == .queue
        let showingList = controller.showingCompanionList
        let queueRows = companionQueueRows()
        if studio {
            drawStudioTitle("PLAYLIST", shaded: shaded, grille: false)
            if controller.showingCompanionPlaylistChrome {
                drawCompanionPaneTabs()
                let caption = StudioType.ellipsize(controller.companionPlaylistTitle, maxWidth: S(70), size: S(7))
                StudioType.draw(caption, at: NSPoint(x: S(78), y: S(3.5)), color: p.muted, size: S(7), digits: true)
            } else {
                StudioType.draw("\(model.rows.count) ITEMS", at: NSPoint(x: S(148), y: S(3.5)), color: p.muted, size: S(7), digits: true)
            }
        } else {
            PixelFont.draw(controller.showingCompanionPlaylistChrome ? controller.companionPlaylistTitle : "PLAYLIST", at: NSPoint(x: 6, y: 3), color: p.ink, size: 8)
            drawTitleKey("shade", x: 236, label: shaded ? "□" : "–")
            drawTitleKey("close", x: 254, label: "×")
        }
        if shaded { return }

        let listTop: CGFloat = 18
        let deckTop = height - 24
        let listHeight = deckTop - listTop - 4
        drawAperture(R(8, listTop, 259, listHeight), radius: 3)

        if showingList {
            controller.autoScrollCompanionPlaylistIfNeeded(visible: Int((listHeight - 4) / CompactMetrics.playlistRow))
            drawCompanionListRows(controller.companionListRows, listHeight: listHeight)
            if let note = controller.companionPlaylistNote, !controller.companionListRows.isEmpty {
                let line = StudioType.ellipsize(note, maxWidth: S(243), size: S(7))
                StudioType.draw(line, at: NSPoint(x: S(16), y: S(height - 34)), color: p.tertiary, size: S(7))
            }
        } else if showingQueue || (controller.showingCompanionPlaylistChrome && controller.companionPlaylistPane == .queue) {
            drawQueueRows(queueRows, listHeight: listHeight)
        } else if model.rows.isEmpty {
            if studio {
                let hint = controller.playlistHint
                StudioType.draw(hint, at: NSPoint(x: S(16), y: S(28)), color: p.playlistNormal, size: S(9))
            } else {
                PixelFont.draw("DROP FILES OR PRESS OPEN", at: NSPoint(x: 16, y: 28), color: p.muted, size: 8)
            }
        } else {
            let visible = Int((listHeight - 4) / CompactMetrics.playlistRow)
            for i in 0..<min(visible, model.rows.count) {
                let y = 20 + CGFloat(i) * CompactMetrics.playlistRow
                let selected = i == (model.selectedIndex ?? -1)
                let current = i == (model.currentIndex ?? -1)
                if current, studio {
                    fill(R(10, y, 255, 12), p.playlistSelected)
                    fill(R(10, y + 1, 2, 10), p.accent)
                } else if selected {
                    fill(R(10, y, 255, 12), p.playlistSelected)
                }
                if studio, i + 1 < min(visible, model.rows.count) {
                    NSColor(srgbRed: 38 / 255, green: 38 / 255, blue: 36 / 255, alpha: 1).setFill()
                    fill(R(12, y + 12, 251, 0.5), NSColor(srgbRed: 38 / 255, green: 38 / 255, blue: 36 / 255, alpha: 1))
                }
                let color = selected || current ? p.playlistCurrent : p.playlistNormal
                if studio {
                    StudioType.draw(String(format: "%d", i + 1), at: NSPoint(x: S(16), y: S(y + 1.5)), color: color, size: S(9), digits: true)
                    let durationText: String
                    if let duration = model.rows[i].durationSecs, duration >= 0 {
                        durationText = formatClock(duration)
                    } else {
                        durationText = "—"
                    }
                    let durationWidth = StudioType.width(durationText, size: S(8), digits: true)
                    let titleMax = S(259) - S(32) - durationWidth - S(10)
                    let title = StudioType.ellipsize(model.rows[i].title, maxWidth: titleMax, size: S(9))
                    StudioType.draw(title, at: NSPoint(x: S(32), y: S(y + 1.5)), color: color, size: S(9))
                    StudioType.drawRight(
                        durationText,
                        right: S(259),
                        y: S(y + 1.5),
                        color: p.tertiary,
                        size: S(8),
                        digits: true
                    )
                } else {
                    PixelFont.draw("\(i + 1)  \(model.rows[i].title)", at: NSPoint(x: 12, y: y + 2), color: color, size: 7)
                }
            }
        }

        if studio {
            fill(R(0, deckTop, 275, height - deckTop), p.panel)
        }
        p.line.setFill()
        fill(R(1, deckTop, 273, studio ? 0.5 : 1), p.line)
        let keyH: CGFloat = studio ? 13 : 12
        let keyW: CGFloat = studio ? 32 : 28
        let matrix = controller.controlMatrix
        drawKey("add", rect: NSRect(x: 8, y: height - 18, width: keyW, height: keyH), label: "ADD", active: false, enabled: matrix.playlistAdd.enabled)
        drawKey("rem", rect: NSRect(x: studio ? 44 : 40, y: height - 18, width: keyW, height: keyH), label: "REM", active: false, enabled: matrix.playlistRemove.enabled)
        drawKey("clear", rect: NSRect(x: studio ? 80 : 72, y: height - 18, width: keyW, height: keyH), label: "CLR", active: false, enabled: matrix.playlistClear.enabled)
        let durations: [Double?]
        if showingList {
            durations = controller.companionListRows.map(\.durationSecs)
        } else if showingQueue || (controller.showingCompanionPlaylistChrome && controller.companionPlaylistPane == .queue) {
            durations = queueRows.map(\.durationSecs)
        } else {
            durations = model.rows.map(\.durationSecs)
        }
        if let total = companionPlaylistTotalLabel(durations) {
            if studio {
                StudioType.drawRight(total, right: S(267), y: S(height - 16), color: p.ink, size: S(9), digits: true)
            } else {
                PixelFont.draw(total, at: NSPoint(x: 220, y: height - 16), color: p.ok, size: 8)
            }
        }
    }

    override func tooltip(for id: String?) -> String? {
        guard let id else { return nil }
        let matrix = controller.controlMatrix
        switch id {
        case "add": return matrix.playlistAdd.tooltip
        case "rem": return matrix.playlistRemove.tooltip
        case "clear": return matrix.playlistClear.tooltip
        default: return nil
        }
    }

    override func hoverTarget(_ pt: NSPoint) -> String? {
        if hit(pt, NSRect(x: studio ? 241 : 236, y: 2.5, width: studio ? 12 : 16, height: 9)) { return "shade" }
        if hit(pt, NSRect(x: studio ? 255 : 254, y: 2.5, width: studio ? 12 : 16, height: 9)) { return "close" }
        if controller.playlistShaded { return nil }
        let height = controller.playlistHeight
        let keyW: CGFloat = studio ? 32 : 28
        if hit(pt, NSRect(x: 8, y: height - 18, width: keyW, height: 13)) { return "add" }
        if hit(pt, NSRect(x: studio ? 44 : 40, y: height - 18, width: keyW, height: 13)) { return "rem" }
        if hit(pt, NSRect(x: studio ? 80 : 72, y: height - 18, width: keyW, height: 13)) { return "clear" }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pt.y <= 14 {
            if titleHit(pt, x: studio ? 241 : 236, width: studio ? 12 : 16) { onAction?("shade"); return }
            if titleHit(pt, x: studio ? 255 : 254, width: studio ? 12 : 16) { onAction?("close"); return }
            if controller.showingCompanionPlaylistChrome, hit(pt, NSRect(x: 168, y: 2.5, width: 28, height: 9)) {
                controller.companionPlaylistPane = .list
                controller.playlistScroll = 0
                controller.refresh()
                return
            }
            if controller.showingCompanionPlaylistChrome, hit(pt, NSRect(x: 198, y: 2.5, width: 34, height: 9)) {
                controller.companionPlaylistPane = .queue
                controller.playlistScroll = 0
                controller.refresh()
                return
            }
            beginTitleDrag()
            return
        }
        if controller.playlistShaded { return }
        let height = controller.playlistHeight
        let keyW: CGFloat = studio ? 32 : 28
        let matrix = controller.controlMatrix
        if hit(pt, NSRect(x: 8, y: height - 18, width: keyW, height: 13)) {
            guard matrix.playlistAdd.enabled else { return }
            pressed = "add"
            needsDisplay = true
            onAction?("add")
            pressed = nil
            needsDisplay = true
            return
        }
        if hit(pt, NSRect(x: studio ? 44 : 40, y: height - 18, width: keyW, height: 13)) {
            guard matrix.playlistRemove.enabled else { return }
            pressed = "rem"
            needsDisplay = true
            onAction?("rem")
            pressed = nil
            needsDisplay = true
            return
        }
        if hit(pt, NSRect(x: studio ? 80 : 72, y: height - 18, width: keyW, height: 13)) {
            guard matrix.playlistClear.enabled else { return }
            pressed = "clear"
            needsDisplay = true
            onAction?("clear")
            pressed = nil
            needsDisplay = true
            return
        }
        if pt.y >= 18, pt.y <= height - 24 {
            let row = Int((pt.y - 20) / CompactMetrics.playlistRow)
            if controller.showingCompanionList {
                let index = row + controller.playlistScroll
                let count = controller.companionListRows.count
                if index >= 0, index < count {
                    controller.selectedPlaylistIndex = index
                    if event.clickCount >= 2 {
                        controller.playCompanionQueue(index: index)
                    }
                    controller.refresh()
                }
            } else if controller.companionPlaylistPane == .queue,
                      controller.showingCompanionQueue || controller.showingCompanionPlaylistChrome {
                let count = companionQueueRows().count
                if row >= 0, row < count {
                    controller.selectedPlaylistIndex = row
                    if event.clickCount >= 1 {
                        controller.playCompanionQueue(index: row)
                    }
                    controller.refresh()
                }
            } else if controller.model.rows.indices.contains(row) {
                controller.selectedPlaylistIndex = row
                if event.clickCount >= 2 { _ = controller.engine.playlistPlay(index: row) }
                controller.refresh()
            }
        }
        window?.makeFirstResponder(self)
    }

    override func mouseDragged(with event: NSEvent) {
        if continueTitleDragIfNeeded() { return }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if endTitleDragIfNeeded() { return }
        super.mouseUp(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let visible = max(Int((controller.playlistHeight - 46) / CompactMetrics.playlistRow), 1)
        let count: Int
        if controller.showingCompanionList {
            count = controller.companionListRows.count
        } else if controller.showingCompanionPlaylistChrome {
            count = companionQueueRows().count
        } else {
            count = controller.model.rows.count
        }
        let delta = event.scrollingDeltaY > 0 ? -1 : (event.scrollingDeltaY < 0 ? 1 : 0)
        if delta != 0 {
            controller.scrollCompanionPlaylist(by: delta, visible: visible, count: count)
        }
    }

    private func drawCompanionPaneTabs() {
        let p = controller.palette
        let listOn = controller.companionPlaylistPane == .list
        StudioType.draw("LIST", at: NSPoint(x: S(168), y: S(3.5)), color: listOn ? p.ink : p.muted, size: S(7), weight: .medium)
        StudioType.draw("QUEUE", at: NSPoint(x: S(198), y: S(3.5)), color: listOn ? p.muted : p.ink, size: S(7), weight: .medium)
    }

    private func drawCompanionListRows(_ rows: [SpotifyQueueItem], listHeight: CGFloat) {
        let p = controller.palette
        if rows.isEmpty {
            let hint: String
            if let note = controller.companionPlaylistNote, !note.isEmpty {
                hint = note
            } else if controller.showingSpotifyListPane || controller.showingYouTubeListPane {
                hint = "Loading list…"
            } else {
                hint = controller.playlistHint
            }
            let line = StudioType.ellipsize(hint, maxWidth: S(243), size: S(9))
            StudioType.draw(line, at: NSPoint(x: S(16), y: S(28)), color: p.playlistNormal, size: S(9))
            return
        }
        let visible = Int((listHeight - 4) / CompactMetrics.playlistRow)
        let start = min(max(controller.playlistScroll, 0), max(rows.count - 1, 0))
        for offset in 0..<min(visible, max(rows.count - start, 0)) {
            let i = start + offset
            let y = 20 + CGFloat(offset) * CompactMetrics.playlistRow
            let current = i == (controller.companionListCurrentIndex ?? -1)
            let selected = i == controller.selectedPlaylistIndex
            if current, studio {
                fill(R(10, y, 255, 12), p.playlistSelected)
                fill(R(10, y + 1, 2, 10), p.accent)
            } else if selected {
                fill(R(10, y, 255, 12), p.playlistSelected)
            }
            let color = selected || current ? p.playlistCurrent : p.playlistNormal
            StudioType.draw(String(format: "%d", i + 1), at: NSPoint(x: S(16), y: S(y + 1.5)), color: color, size: S(9), digits: true)
            let durationText: String
            if let duration = rows[i].durationSecs, duration >= 0 {
                durationText = formatClock(duration)
            } else {
                durationText = "—"
            }
            let durationWidth = StudioType.width(durationText, size: S(8), digits: true)
            let titleMax = S(259) - S(32) - durationWidth - S(10)
            let title = StudioType.ellipsize(rows[i].displayTitle, maxWidth: titleMax, size: S(9))
            StudioType.draw(title, at: NSPoint(x: S(32), y: S(y + 1.5)), color: color, size: S(9))
            StudioType.drawRight(durationText, right: S(259), y: S(y + 1.5), color: p.tertiary, size: S(8), digits: true)
        }
    }

    private func companionQueueRows() -> [SpotifyQueueItem] {
        if controller.showingYouTubeQueue {
            return controller.youtubeQueueRows.map {
                SpotifyQueueItem(
                    title: $0.title,
                    artist: $0.artist,
                    durationSecs: $0.durationSecs,
                    uri: $0.videoId
                )
            }
        }
        return controller.spotifyQueueRows
    }

    private func drawQueueRows(_ rows: [SpotifyQueueItem], listHeight: CGFloat) {
        let p = controller.palette
        if rows.isEmpty {
            if studio {
                StudioType.draw(controller.playlistHint, at: NSPoint(x: S(16), y: S(28)), color: p.playlistNormal, size: S(9))
            }
            return
        }
        let visible = Int((listHeight - 4) / CompactMetrics.playlistRow)
        for i in 0..<min(visible, rows.count) {
            let y = 20 + CGFloat(i) * CompactMetrics.playlistRow
            let current = i == 0
            if current, studio {
                fill(R(10, y, 255, 12), p.playlistSelected)
                fill(R(10, y + 1, 2, 10), p.accent)
            }
            if studio, i + 1 < min(visible, rows.count) {
                NSColor(srgbRed: 38 / 255, green: 38 / 255, blue: 36 / 255, alpha: 1).setFill()
                fill(R(12, y + 12, 251, 0.5), NSColor(srgbRed: 38 / 255, green: 38 / 255, blue: 36 / 255, alpha: 1))
            }
            let color = current ? p.playlistCurrent : p.playlistNormal
            if studio {
                StudioType.draw(String(format: "%d", i + 1), at: NSPoint(x: S(16), y: S(y + 1.5)), color: color, size: S(9), digits: true)
                let durationText: String
                if let duration = rows[i].durationSecs, duration >= 0 {
                    durationText = formatClock(duration)
                } else {
                    durationText = "—"
                }
                let durationWidth = StudioType.width(durationText, size: S(8), digits: true)
                let titleMax = S(259) - S(32) - durationWidth - S(10)
                let title = StudioType.ellipsize(rows[i].displayTitle, maxWidth: titleMax, size: S(9))
                StudioType.draw(title, at: NSPoint(x: S(32), y: S(y + 1.5)), color: color, size: S(9))
                StudioType.drawRight(
                    durationText,
                    right: S(259),
                    y: S(y + 1.5),
                    color: p.tertiary,
                    size: S(8),
                    digits: true
                )
            } else {
                PixelFont.draw("\(i + 1)  \(rows[i].displayTitle)", at: NSPoint(x: 12, y: y + 2), color: color, size: 7)
            }
        }
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126:
            controller.selectedPlaylistIndex = max(controller.selectedPlaylistIndex - 1, 0)
            controller.refresh()
        case 125:
            let count: Int
            if controller.showingCompanionList {
                count = controller.companionListRows.count
            } else if controller.showingCompanionPlaylistChrome {
                count = companionQueueRows().count
            } else {
                count = controller.model.rows.count
            }
            controller.selectedPlaylistIndex = min(controller.selectedPlaylistIndex + 1, max(count - 1, 0))
            controller.refresh()
        case 36:
            if controller.showingCompanionList || controller.showingCompanionQueue {
                controller.playCompanionQueue(index: controller.selectedPlaylistIndex)
            } else {
                _ = controller.engine.playlistPlay(index: controller.selectedPlaylistIndex)
            }
            controller.refresh()
        case 51, 117:
            if controller.controlMatrix.playlistRemove.enabled {
                onAction?("rem")
            }
        default:
            super.keyDown(with: event)
        }
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
