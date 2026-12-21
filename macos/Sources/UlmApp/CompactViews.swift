import AppKit
import UlmCore

/// Shared hit-tested compact chrome view.
class CompactChromeView: NSView {
    unowned let controller: PlayerController
    var pressed: String?
    var onAction: ((String) -> Void)?

    init(controller: PlayerController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.minificationFilter = .nearest
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    var studio: Bool { !controller.palette.isClassic }
    var scale: CGFloat { CGFloat(controller.scale.rawValue) }

    var logicalSize: NSSize {
        NSSize(width: CompactMetrics.width, height: CompactMetrics.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        if studio {
            ctx.setShouldAntialias(true)
            NSGraphicsContext.current?.shouldAntialias = true
            drawLogical()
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

    func drawLogical() {}

    func logicalPoint(from event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        return NSPoint(x: p.x / scale, y: p.y / scale)
    }

    func S(_ value: CGFloat) -> CGFloat { studio ? value * scale : value }

    func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        NSRect(x: S(x), y: S(y), width: S(w), height: S(h))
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

    func hairline() -> CGFloat { studio ? max(0.5, 0.5 * scale) : 1 }

    func drawChassis(height: CGFloat) {
        let p = controller.palette
        fill(R(0, 0, 275, height), p.canvas)
        stroke(R(0, 0, 275, height), studio ? p.frame : p.ink, width: hairline())
        fill(R(1, 1, 273, 13), p.canvas)
        p.line.setFill()
        R(1, 14, 273, studio ? 0.5 : 1).fill()
    }

    func drawTitleKey(_ id: String, x: CGFloat, label: String) {
        drawKey(id, rect: NSRect(x: x, y: 2.5, width: 16, height: 9), label: label, active: false)
    }

    func drawKey(_ id: String, rect: NSRect, label: String, active: Bool, play: Bool = false) {
        let p = controller.palette
        let scaled = R(rect.minX, rect.minY, rect.width, rect.height)
        let pressedNow = pressed == id
        let radius = studio ? S(2.5) : 0
        let bg: NSColor
        let fg: NSColor
        if play {
            bg = pressedNow ? p.pressed : p.accent
            fg = p.canvas
        } else if pressedNow {
            bg = p.pressed
            fg = p.ink
        } else if active {
            bg = p.ink
            fg = p.canvas
        } else {
            bg = studio ? p.key : p.panel
            fg = p.ink
        }
        if studio {
            fillRound(scaled, bg, radius: radius)
            strokeRound(scaled, play ? p.accent : (active ? p.ink : p.keyLine), radius: radius, width: hairline())
            StudioType.drawCentered(label, in: scaled, color: fg, size: S(7), weight: .medium)
        } else {
            fill(scaled, bg)
            stroke(scaled, p.ink)
            PixelFont.draw(label, at: NSPoint(x: scaled.minX + 2, y: scaled.minY + 1), color: fg, size: 7)
        }
    }

    func drawAperture(_ rect: NSRect, radius: CGFloat = 2) {
        let p = controller.palette
        if studio {
            fillRound(rect, p.visBg, radius: S(radius))
            strokeRound(rect, p.frame, radius: S(radius), width: hairline())
        } else {
            fill(rect, p.visBg)
            stroke(rect, p.line, width: 1)
        }
    }
}

final class MainPlayerView: CompactChromeView {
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
        StudioType.draw("ULM", at: NSPoint(x: S(8), y: S(3)), color: p.tertiary, size: S(8), weight: .semibold, tracking: S(0.8))
        drawTitleKey("shade", x: 236, label: shaded ? "□" : "–")
        drawTitleKey("close", x: 254, label: "×")

        if shaded {
            let title = StudioType.ellipsize(model.currentTitle, maxWidth: S(140), size: S(8))
            StudioType.draw(title, at: NSPoint(x: S(40), y: S(2.5)), color: p.ink, size: S(8))
            StudioType.draw(timeLabel(model), at: NSPoint(x: S(188), y: S(2.5)), color: p.ink, size: S(8), digits: true)
            return
        }

        let aperture = R(8, 18, 259, 40)
        drawAperture(aperture, radius: 2)
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(roundedRect: aperture.insetBy(dx: S(1), dy: S(1)), xRadius: S(2), yRadius: S(2)).addClip()

        StudioType.draw(timeLabel(model), at: NSPoint(x: S(16), y: S(22)), color: p.visFg, size: S(13), weight: .medium, digits: true)
        let duration = model.durationSecs.map(formatClock) ?? "--:--"
        StudioType.draw("/ \(duration)", at: NSPoint(x: S(62), y: S(26)), color: NSColor(srgbRed: 140 / 255, green: 135 / 255, blue: 126 / 255, alpha: 1), size: S(8), digits: true)
        drawVisualizer(in: R(16, 38, 92, 16))

        let title = StudioType.ellipsize(model.currentTitle, maxWidth: S(140), size: S(10), weight: .medium)
        StudioType.draw(title, at: NSPoint(x: S(120), y: S(22)), color: p.visFg, size: S(10), weight: .medium)
        StudioType.draw(metadataLine(), at: NSPoint(x: S(120), y: S(38)), color: NSColor(srgbRed: 140 / 255, green: 135 / 255, blue: 126 / 255, alpha: 1), size: S(8), digits: true)
        NSGraphicsContext.current?.restoreGraphicsState()

        fill(R(1, 61, 273, 54), p.panel)
        p.line.setFill()
        R(1, 60, 273, 0.5).fill()

        drawSeek(model)
        drawTransport(model)
        drawVolume(model)
        drawKey("eqwin", rect: NSRect(x: 8, y: 96, width: 28, height: 12), label: "EQ", active: controller.eqVisible)
        drawKey("plwin", rect: NSRect(x: 40, y: 96, width: 28, height: 12), label: "PL", active: controller.playlistVisible)
        drawKey("shuffle", rect: NSRect(x: 72, y: 96, width: 28, height: 12), label: "SHF", active: model.shuffle)
        let rpt = model.repeatMode == .one ? "R1" : "RPT"
        drawKey("repeat", rect: NSRect(x: 104, y: 96, width: 28, height: 12), label: rpt, active: model.repeatMode != .off)
        drawKey("open", rect: NSRect(x: 136, y: 96, width: 36, height: 12), label: "OPEN", active: false)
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
        drawTitleKey("shade", x: 236, label: shaded ? "□" : "–")
        drawTitleKey("close", x: 254, label: "×")
        if shaded {
            PixelFont.draw(model.currentTitle, at: NSPoint(x: 36, y: 3), color: p.ink, size: 8)
            PixelFont.draw(timeLabel(model), at: NSPoint(x: 186, y: 3), color: p.ok, size: 8)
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
        drawKey("eqwin", rect: NSRect(x: 232, y: 80, width: 18, height: 10), label: "EQ", active: controller.eqVisible)
        drawKey("plwin", rect: NSRect(x: 252, y: 80, width: 18, height: 10), label: "PL", active: controller.playlistVisible)
        drawKey("shuffle", rect: NSRect(x: 8, y: 104, width: 48, height: 10), label: "SHUFFLE", active: model.shuffle)
        drawKey("repeat", rect: NSRect(x: 60, y: 104, width: 44, height: 10), label: "REPEAT", active: model.repeatMode != .off)
        drawKey("open", rect: NSRect(x: 108, y: 104, width: 32, height: 10), label: "OPEN", active: false)
    }

    private func timeLabel(_ model: TransportModel) -> String {
        if controller.showRemaining, let duration = model.durationSecs {
            return "−" + formatClock(max(duration - model.positionSecs, 0))
        }
        return formatClock(model.positionSecs)
    }

    private func metadataLine() -> String {
        let path = controller.engine.path
        let ext = URL(fileURLWithPath: path).pathExtension.uppercased()
        let channels = controller.engine.trackChannels
        let rate = controller.engine.trackSampleRate
        if path.isEmpty { return "LOCAL · LOSSLESS" }
        let codec = ext.isEmpty ? "AUDIO" : ext
        let khz = rate > 0 ? String(format: "%.1f kHz", Double(rate) / 1000) : "— kHz"
        let ch = channels == 1 ? "MONO" : "STEREO"
        return "\(codec) · \(khz) · \(ch)"
    }

    private func drawVisualizer(in aperture: NSRect) {
        let p = controller.palette
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(rect: aperture).addClip()
        if controller.visOscilloscope {
            let samples = controller.engine.oscilloscope(count: Int(aperture.width / max(S(1), 1)))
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
            let bars = controller.engine.spectrum(bands: 18)
            let values = bars.isEmpty ? [Float](repeating: 0.08, count: 18) : bars
            let gap = S(1)
            let bw = max(S(2), (aperture.width - gap * CGFloat(values.count - 1)) / CGFloat(values.count))
            for (i, value) in values.enumerated() {
                let h = min(aperture.height, max(S(1), CGFloat(value) * aperture.height))
                fill(
                    NSRect(
                        x: aperture.minX + CGFloat(i) * (bw + gap),
                        y: aperture.maxY - h,
                        width: bw,
                        height: h
                    ),
                    studio ? p.visFg : p.ok
                )
            }
        }
        NSGraphicsContext.current?.restoreGraphicsState()
    }

    private func drawSeek(_ model: TransportModel) {
        let p = controller.palette
        let y: CGFloat = studio ? 66 : 66
        let track = R(8, y, 259, 3)
        fill(track, studio ? p.canvas : p.panel)
        stroke(track, p.line, width: hairline())
        let duration = max(model.durationSecs ?? 0, 0.001)
        let t = CGFloat(min(max(model.positionSecs / duration, 0), 1))
        fill(NSRect(x: track.minX, y: track.minY, width: track.width * t, height: track.height), p.ink)
        let knob = NSRect(x: track.minX + (track.width - S(7)) * t, y: S(y - 3), width: S(7), height: S(9))
        if studio {
            fillRound(knob, p.canvas, radius: S(2))
            strokeRound(knob, p.keyLine, radius: S(2), width: hairline())
            fill(NSRect(x: knob.midX - S(0.5), y: knob.minY + S(2), width: S(1), height: S(5)), p.ink)
        } else {
            fill(knob, p.ink)
        }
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
        let y: CGFloat = studio ? 76 : 80
        let rect = R(x, y, 24, 16)
        let pressedNow = pressed == id
        let bg: NSColor
        let ink: NSColor
        if play {
            bg = pressedNow ? p.pressed : p.accent
            ink = pressedNow ? p.ink : p.canvas
        } else if pressedNow {
            bg = p.pressed
            ink = p.ink
        } else if active {
            bg = p.ink
            ink = p.canvas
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
        let cx = rect.minX
        switch kind {
        case .prev:
            NSRect(x: cx + S(7), y: rect.minY + S(4), width: S(1), height: S(8)).fill()
            triangle(x: cx + S(16), cy: rect.midY, dir: -1)
        case .play:
            triangle(x: cx + S(9), cy: rect.midY, dir: 1)
        case .pause:
            NSRect(x: cx + S(8), y: rect.minY + S(4), width: S(3), height: S(8)).fill()
            NSRect(x: cx + S(13), y: rect.minY + S(4), width: S(3), height: S(8)).fill()
        case .stop:
            NSRect(x: cx + S(8), y: rect.minY + S(4), width: S(8), height: S(8)).fill()
        case .next:
            triangle(x: cx + S(8), cy: rect.midY, dir: 1)
            NSRect(x: cx + S(16), y: rect.minY + S(4), width: S(1), height: S(8)).fill()
        }
    }

    private func triangle(x: CGFloat, cy: CGFloat, dir: CGFloat) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: cy - S(4)))
        path.line(to: NSPoint(x: x + S(7) * dir, y: cy))
        path.line(to: NSPoint(x: x, y: cy + S(4)))
        path.close()
        path.fill()
    }

    private func drawVolume(_ model: TransportModel) {
        let p = controller.palette
        let labelY: CGFloat = studio ? 78 : 78
        let trackY: CGFloat = studio ? 84 : 90
        if studio {
            StudioType.draw("VOL", at: NSPoint(x: S(156), y: S(labelY)), color: p.tertiary, size: S(7))
        } else {
            PixelFont.draw("VOL", at: NSPoint(x: 154, y: 78), color: p.muted, size: 7)
        }
        let x: CGFloat = studio ? 156 : 154
        let track = R(x, trackY, 70, 2)
        fill(track, p.line)
        fill(NSRect(x: track.minX, y: track.minY, width: track.width * CGFloat(model.volume), height: track.height), p.ink)
        let knob = NSRect(x: track.minX + (track.width - S(7)) * CGFloat(model.volume), y: S(trackY - 3), width: S(7), height: S(8))
        if studio {
            fillRound(knob, p.canvas, radius: S(2))
            strokeRound(knob, p.keyLine, radius: S(2), width: hairline())
        } else {
            fill(knob, p.ink)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pt.y <= 14 {
            if hit(pt, NSRect(x: 236, y: 2.5, width: 16, height: 9)) { onAction?("shade"); return }
            if hit(pt, NSRect(x: 254, y: 2.5, width: 16, height: 9)) { onAction?("close"); return }
            window?.performDrag(with: event)
            return
        }
        if controller.mainShaded { return }
        pressed = hitTarget(pt)
        needsDisplay = true
        if pressed == "seek" { seek(to: pt) }
        else if pressed == "volume" { volume(to: pt) }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pressed == "seek" { seek(to: pt) }
        if pressed == "volume" { volume(to: pt) }
    }

    override func mouseUp(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        defer { pressed = nil; needsDisplay = true }
        guard let id = pressed ?? hitTarget(pt) else { return }
        switch id {
        case "time":
            controller.showRemaining.toggle()
            controller.refresh()
        case "vis":
            controller.visOscilloscope.toggle()
            controller.refresh()
        case "seek", "volume", "shade", "close":
            break
        default:
            onAction?(id)
        }
    }

    private func hitTarget(_ pt: NSPoint) -> String? {
        if studio {
            if hit(pt, NSRect(x: 8, y: 18, width: 108, height: 40)) { return pt.y < 36 ? "time" : "vis" }
            if hit(pt, NSRect(x: 8, y: 62, width: 259, height: 12)) { return "seek" }
            if hit(pt, NSRect(x: 8, y: 76, width: 24, height: 16)) { return "prev" }
            if hit(pt, NSRect(x: 36, y: 76, width: 24, height: 16)) { return "play" }
            if hit(pt, NSRect(x: 64, y: 76, width: 24, height: 16)) { return "pause" }
            if hit(pt, NSRect(x: 92, y: 76, width: 24, height: 16)) { return "stop" }
            if hit(pt, NSRect(x: 120, y: 76, width: 24, height: 16)) { return "next" }
            if hit(pt, NSRect(x: 156, y: 78, width: 70, height: 14)) { return "volume" }
            if hit(pt, NSRect(x: 8, y: 96, width: 28, height: 12)) { return "eqwin" }
            if hit(pt, NSRect(x: 40, y: 96, width: 28, height: 12)) { return "plwin" }
            if hit(pt, NSRect(x: 72, y: 96, width: 28, height: 12)) { return "shuffle" }
            if hit(pt, NSRect(x: 104, y: 96, width: 28, height: 12)) { return "repeat" }
            if hit(pt, NSRect(x: 136, y: 96, width: 36, height: 12)) { return "open" }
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
        if hit(pt, NSRect(x: 8, y: 104, width: 48, height: 10)) { return "shuffle" }
        if hit(pt, NSRect(x: 60, y: 104, width: 44, height: 10)) { return "repeat" }
        if hit(pt, NSRect(x: 108, y: 104, width: 32, height: 10)) { return "open" }
        return nil
    }

    private func seek(to pt: NSPoint) {
        let t = min(max((pt.x - 8) / 259, 0), 1)
        let duration = controller.engine.durationSecs
        if duration > 0 {
            _ = controller.engine.seek(seconds: duration * Double(t))
            controller.refresh()
        }
    }

    private func volume(to pt: NSPoint) {
        let x: CGFloat = studio ? 156 : 154
        let t = min(max((pt.x - x) / 70, 0), 1)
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
            StudioType.draw("EQUALIZER", at: NSPoint(x: S(8), y: S(3)), color: p.tertiary, size: S(8), weight: .semibold, tracking: S(0.6))
        } else {
            PixelFont.draw("EQUALIZER", at: NSPoint(x: 6, y: 3), color: p.ink, size: 8)
        }
        drawKey("eqon", rect: NSRect(x: 148, y: 2.5, width: 22, height: 9), label: "ON", active: controller.engine.eqEnabled)
        drawKey("preset", rect: NSRect(x: 174, y: 2.5, width: 42, height: 9), label: "PRESET", active: false)
        drawTitleKey("shade", x: 236, label: shaded ? "□" : "–")
        drawTitleKey("close", x: 254, label: "×")
        if shaded { return }

        if studio {
            fill(R(1, 61, 273, 54), p.canvas)
        }

        var values = [controller.engine.preampDb]
        for i in 0..<10 { values.append(controller.engine.eqBand(i)) }
        p.line.setFill()
        R(12, 54, 252, studio ? 0.5 : 1).fill()
        drawCurve(values)
        for (i, label) in labels.enumerated() {
            let x = CGFloat(10 + i * 24)
            drawSlider(x: x, db: values[i], preamp: i == 0)
            if studio {
                StudioType.drawCentered(label, in: R(x - 4, 94, 22, 12), color: p.muted, size: S(7), digits: true)
            } else {
                PixelFont.draw(label, at: NSPoint(x: x, y: 97), color: p.muted, size: 6)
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
            R(x + 3, 22 + CGFloat(tick) * 16, 8, studio ? 0.5 : 1).fill()
        }
        let t = CGFloat((db + 12) / 24).clamped(to: 0...1)
        let knob = R(x, 22 + (1 - t) * 56, 14, 8)
        if studio {
            fillRound(knob, p.canvas, radius: S(2))
            strokeRound(knob, p.keyLine, radius: S(2), width: hairline())
            fill(NSRect(x: knob.minX + S(2), y: knob.midY - S(0.5), width: S(10), height: S(1)), preamp ? p.accent : p.ink)
        } else {
            fill(knob, p.ink)
        }
    }

    private func drawCurve(_ values: [Float]) {
        let p = controller.palette
        (studio ? p.accent.withAlphaComponent(0.35) : p.ok).setStroke()
        let path = NSBezierPath()
        path.lineWidth = max(1, S(1))
        for i in 1..<values.count {
            let x = S(CGFloat(10 + i * 24) + 7)
            let t = CGFloat((values[i] + 12) / 24).clamped(to: 0...1)
            let y = S(22 + (1 - t) * 56 + 4)
            if i == 1 { path.move(to: NSPoint(x: x, y: y)) }
            else { path.line(to: NSPoint(x: x, y: y)) }
        }
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pt.y <= 14 {
            if hit(pt, NSRect(x: 148, y: 2.5, width: 22, height: 9)) { onAction?("eqon"); return }
            if hit(pt, NSRect(x: 174, y: 2.5, width: 42, height: 9)) { showPresets(); return }
            if hit(pt, NSRect(x: 236, y: 2.5, width: 16, height: 9)) { onAction?("shade"); return }
            if hit(pt, NSRect(x: 254, y: 2.5, width: 16, height: 9)) { onAction?("close"); return }
            window?.performDrag(with: event)
            return
        }
        if controller.eqShaded { return }
        applySlider(pt)
    }

    override func mouseDragged(with event: NSEvent) { applySlider(logicalPoint(from: event)) }

    private func applySlider(_ pt: NSPoint) {
        guard pt.y >= 22, pt.y <= 90 else { return }
        for i in 0..<11 {
            let x = CGFloat(10 + i * 24)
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
        if studio {
            StudioType.draw("PLAYLIST", at: NSPoint(x: S(8), y: S(3)), color: p.tertiary, size: S(8), weight: .semibold, tracking: S(0.6))
            StudioType.draw("\(model.rows.count) ITEMS", at: NSPoint(x: S(168), y: S(3.5)), color: p.muted, size: S(7), digits: true)
        } else {
            PixelFont.draw("PLAYLIST", at: NSPoint(x: 6, y: 3), color: p.ink, size: 8)
        }
        drawTitleKey("shade", x: 236, label: shaded ? "□" : "–")
        drawTitleKey("close", x: 254, label: "×")
        if shaded { return }

        let listTop: CGFloat = 18
        let deckTop = height - 24
        let listHeight = deckTop - listTop - 4
        drawAperture(R(8, listTop, 259, listHeight), radius: 2)

        if model.rows.isEmpty {
            if studio {
                StudioType.draw("Drop files or press Open", at: NSPoint(x: S(16), y: S(28)), color: p.playlistNormal, size: S(9))
            } else {
                PixelFont.draw("DROP FILES OR PRESS OPEN", at: NSPoint(x: 16, y: 28), color: p.muted, size: 8)
            }
        } else {
            let visible = Int((listHeight - 4) / CompactMetrics.playlistRow)
            for i in 0..<min(visible, model.rows.count) {
                let y = 20 + CGFloat(i) * CompactMetrics.playlistRow
                let selected = i == (model.selectedIndex ?? -1)
                let current = i == (model.currentIndex ?? -1)
                if selected {
                    fill(R(10, y, 255, 12), p.playlistSelected)
                }
                if current, studio {
                    fill(R(10, y + 1, 2, 10), p.accent)
                }
                let raw = "\(i + 1)  \(model.rows[i].title)"
                let color = selected || current ? p.playlistCurrent : p.playlistNormal
                if studio {
                    let title = StudioType.ellipsize(raw, maxWidth: S(240), size: S(9))
                    StudioType.draw(title, at: NSPoint(x: S(16), y: S(y + 1.5)), color: color, size: S(9), digits: true)
                } else {
                    PixelFont.draw(raw, at: NSPoint(x: 12, y: y + 2), color: color, size: 7)
                }
            }
        }

        if studio {
            fill(R(1, deckTop, 273, 23), p.panel)
        }
        p.line.setFill()
        R(1, deckTop, 273, studio ? 0.5 : 1).fill()
        drawKey("add", rect: NSRect(x: 8, y: height - 18, width: 28, height: 12), label: "ADD", active: false)
        drawKey("rem", rect: NSRect(x: 40, y: height - 18, width: 28, height: 12), label: "REM", active: false)
        drawKey("clear", rect: NSRect(x: 72, y: height - 18, width: 28, height: 12), label: "CLR", active: false)
        let total = model.durationSecs.map(formatClock) ?? "--:--"
        if studio {
            let tw = StudioType.width(total, size: S(9), digits: true)
            StudioType.draw(total, at: NSPoint(x: S(259) - tw, y: S(height - 16)), color: p.ink, size: S(9), digits: true)
        } else {
            PixelFont.draw(total, at: NSPoint(x: 220, y: height - 16), color: p.ok, size: 8)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pt.y <= 14 {
            if hit(pt, NSRect(x: 236, y: 2.5, width: 16, height: 9)) { onAction?("shade"); return }
            if hit(pt, NSRect(x: 254, y: 2.5, width: 16, height: 9)) { onAction?("close"); return }
            window?.performDrag(with: event)
            return
        }
        if controller.playlistShaded { return }
        let height = controller.playlistHeight
        if hit(pt, NSRect(x: 8, y: height - 18, width: 28, height: 12)) { onAction?("add"); return }
        if hit(pt, NSRect(x: 40, y: height - 18, width: 28, height: 12)) { onAction?("rem"); return }
        if hit(pt, NSRect(x: 72, y: height - 18, width: 28, height: 12)) { onAction?("clear"); return }
        if pt.y >= 18, pt.y <= height - 24 {
            let index = Int((pt.y - 20) / CompactMetrics.playlistRow)
            if controller.model.rows.indices.contains(index) {
                controller.selectedPlaylistIndex = index
                if event.clickCount >= 2 { _ = controller.engine.playlistPlay(index: index) }
                controller.refresh()
            }
        }
        window?.makeFirstResponder(self)
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126:
            controller.selectedPlaylistIndex = max(controller.selectedPlaylistIndex - 1, 0)
            controller.refresh()
        case 125:
            controller.selectedPlaylistIndex = min(controller.selectedPlaylistIndex + 1, max(controller.model.rows.count - 1, 0))
            controller.refresh()
        case 36:
            _ = controller.engine.playlistPlay(index: controller.selectedPlaylistIndex)
            controller.refresh()
        case 51, 117:
            onAction?("rem")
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
