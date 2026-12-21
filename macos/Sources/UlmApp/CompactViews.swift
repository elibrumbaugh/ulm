import AppKit
import UlmCore

/// Shared hit-tested compact chrome view. Draws at 1×, then nearest-neighbour scales.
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

    var logicalSize: NSSize {
        NSSize(width: CompactMetrics.width, height: CompactMetrics.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let scale = CGFloat(controller.scale.rawValue)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)
        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.current?.shouldAntialias = false
        NSGraphicsContext.current?.imageInterpolation = .none
        drawLogical()
        ctx.restoreGState()
    }

    func drawLogical() {}

    func logicalPoint(from event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        let scale = CGFloat(controller.scale.rawValue)
        return NSPoint(x: p.x / scale, y: p.y / scale)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL] ?? []
        controller.openPaths(urls, append: true)
        return !urls.isEmpty
    }

    func button(
        _ id: String,
        rect: NSRect,
        label: String? = nil,
        fillColor: NSColor,
        ink: NSColor,
        active: Bool = false
    ) {
        let pressedNow = pressed == id
        let bg = pressedNow ? controller.palette.ink : (active ? fillColor : controller.palette.panel)
        let fg = pressedNow || active ? controller.palette.canvas : ink
        fill(rect, bg)
        stroke(rect, controller.palette.ink)
        if let label {
            let w = PixelFont.width(label, size: 7)
            PixelFont.draw(
                label,
                at: NSPoint(x: rect.midX - w / 2, y: rect.minY + 2),
                color: fg,
                size: 7
            )
        }
    }

    func hit(_ point: NSPoint, _ rect: NSRect) -> Bool {
        rect.insetBy(dx: -1, dy: -1).contains(point)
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
        let p = controller.palette
        let model = controller.model
        let shaded = controller.mainShaded
        let height = shaded ? CompactMetrics.shadeHeight : CompactMetrics.height
        fill(NSRect(x: 0, y: 0, width: 275, height: height), p.canvas)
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
        stroke(NSRect(x: 0, y: 0, width: 275, height: height), p.ink)
        fill(NSRect(x: 1, y: 1, width: 273, height: 13), p.panel)
        p.line.setFill()
        NSRect(x: 1, y: 14, width: 273, height: 1).fill()

        PixelFont.draw("ULM", at: NSPoint(x: 6, y: 3), color: p.ink, size: 8)
        button("shade", rect: NSRect(x: 236, y: 3, width: 16, height: 9), label: shaded ? "□" : "–", fillColor: p.panel, ink: p.ink)
        button("close", rect: NSRect(x: 254, y: 3, width: 16, height: 9), label: "×", fillColor: p.panel, ink: p.ink)

        if shaded {
            let title = clip(model.currentTitle.uppercased(), 22)
            PixelFont.draw(title, at: NSPoint(x: 36, y: 3), color: p.ink, size: 8)
            let clock = timeLabel(model)
            PixelFont.draw(clock, at: NSPoint(x: 186, y: 3), color: p.ok, size: 8)
            return
        }

        fill(NSRect(x: 8, y: 20, width: 62, height: 16), p.visBg)
        stroke(NSRect(x: 8, y: 20, width: 62, height: 16), p.line)
        PixelFont.draw(timeLabel(model), at: NSPoint(x: 14, y: 23), color: p.ok, size: 9)

        PixelFont.draw(clip(model.currentTitle.uppercased(), 28), at: NSPoint(x: 78, y: 20), color: p.ink, size: 8)
        let meta = metadataLine()
        PixelFont.draw(meta, at: NSPoint(x: 78, y: 31), color: p.muted, size: 7)

        fill(NSRect(x: 8, y: 42, width: 76, height: 16), p.visBg)
        stroke(NSRect(x: 8, y: 42, width: 76, height: 16), p.line)
        drawVisualizer()

        let stateLabel: String
        switch model.state {
        case .playing: stateLabel = "PLAY"
        case .paused: stateLabel = "PAUSE"
        case .stopped: stateLabel = "STOP"
        }
        PixelFont.draw(stateLabel, at: NSPoint(x: 92, y: 44), color: model.state == .playing ? p.accent : p.muted, size: 8)
        PixelFont.draw("EQ", at: NSPoint(x: 128, y: 44), color: controller.engine.eqEnabled ? p.ok : p.muted, size: 8)
        PixelFont.draw("PL", at: NSPoint(x: 146, y: 44), color: controller.playlistVisible ? p.ok : p.muted, size: 8)
        let duration = model.durationSecs.map(formatClock) ?? "--:--"
        PixelFont.draw("/ \(duration)", at: NSPoint(x: 168, y: 44), color: p.muted, size: 8)

        drawSeek(model)
        drawTransport(model)
        drawVolume(model)

        button("eqwin", rect: NSRect(x: 232, y: 80, width: 18, height: 10), label: "EQ", fillColor: p.ok, ink: p.ink, active: controller.eqVisible)
        button("plwin", rect: NSRect(x: 252, y: 80, width: 18, height: 10), label: "PL", fillColor: p.ok, ink: p.ink, active: controller.playlistVisible)

        p.line.setFill()
        NSRect(x: 1, y: 102, width: 273, height: 1).fill()
        button("shuffle", rect: NSRect(x: 8, y: 104, width: 48, height: 10), label: "SHUFFLE", fillColor: p.ok, ink: p.muted, active: model.shuffle)
        let repeatLabel = model.repeatMode == .one ? "REP 1" : "REPEAT"
        button("repeat", rect: NSRect(x: 60, y: 104, width: 44, height: 10), label: repeatLabel, fillColor: p.ok, ink: p.muted, active: model.repeatMode != .off)
        button("open", rect: NSRect(x: 108, y: 104, width: 32, height: 10), label: "OPEN", fillColor: p.panel, ink: p.ink)
        let rate = controller.engine.trackSampleRate
        let rateLabel = rate > 0 ? String(format: "%.1f", Double(rate) / 1000) : "—"
        PixelFont.draw(rateLabel, at: NSPoint(x: 230, y: 104), color: p.muted, size: 7)
    }

    private func timeLabel(_ model: TransportModel) -> String {
        if controller.showRemaining, let duration = model.durationSecs {
            return "-" + formatClock(max(duration - model.positionSecs, 0))
        }
        return formatClock(model.positionSecs)
    }

    private func metadataLine() -> String {
        let path = controller.engine.path
        let ext = URL(fileURLWithPath: path).pathExtension.uppercased()
        let channels = controller.engine.trackChannels
        if path.isEmpty {
            return "LOCAL  LOSSLESS"
        }
        let codec = ext.isEmpty ? "AUDIO" : ext
        let ch = channels == 1 ? "MONO" : "STEREO"
        return "\(codec)  \(ch)"
    }

    private func drawVisualizer() {
        let p = controller.palette
        if controller.visOscilloscope {
            let samples = controller.engine.oscilloscope(count: 74)
            p.ok.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1
            for (i, sample) in samples.enumerated() {
                let x = 9 + CGFloat(i)
                let y = 50 - CGFloat(sample) * 6
                if i == 0 {
                    path.move(to: NSPoint(x: x, y: y))
                } else {
                    path.line(to: NSPoint(x: x, y: y))
                }
            }
            path.stroke()
        } else {
            let bars = controller.engine.spectrum(bands: 19)
            let values = bars.isEmpty ? [Float](repeating: 0.08, count: 19) : bars
            for (i, value) in values.enumerated() {
                let h = max(1, CGFloat(value) * 13)
                let color = value > 0.66 ? p.accent : p.ok
                fill(NSRect(x: 10 + CGFloat(i) * 4, y: 56 - h, width: 3, height: h), color)
            }
        }
    }

    private func drawSeek(_ model: TransportModel) {
        let p = controller.palette
        fill(NSRect(x: 8, y: 64, width: 259, height: 8), p.panel)
        stroke(NSRect(x: 8, y: 64, width: 259, height: 8), p.line)
        let duration = max(model.durationSecs ?? 0, 0.001)
        let t = CGFloat(min(max(model.positionSecs / duration, 0), 1))
        fill(NSRect(x: 9, y: 65, width: 257 * t, height: 6), p.ok)
        fill(NSRect(x: 8 + 252 * t, y: 63, width: 5, height: 10), p.ink)
    }

    private func drawTransport(_ model: TransportModel) {
        let p = controller.palette
        let playing = model.state == .playing
        transportButton("prev", x: 8, kind: .prev, active: false)
        transportButton("play", x: 36, kind: .play, active: playing)
        transportButton("pause", x: 64, kind: .pause, active: model.state == .paused)
        transportButton("stop", x: 92, kind: .stop, active: model.state == .stopped && model.currentIndex != nil)
        transportButton("next", x: 120, kind: .next, active: false)
        _ = p
    }

    private enum Icon { case prev, play, pause, stop, next }

    private func transportButton(_ id: String, x: CGFloat, kind: Icon, active: Bool) {
        let p = controller.palette
        let rect = NSRect(x: x, y: 80, width: 24, height: 16)
        let pressedNow = pressed == id
        fill(rect, pressedNow ? p.ink : (active ? p.accent : p.panel))
        stroke(rect, p.ink)
        let ink = pressedNow || active ? p.canvas : p.ink
        ink.setFill()
        ink.setStroke()
        switch kind {
        case .prev:
            NSRect(x: x + 7, y: 84, width: 1, height: 8).fill()
            triangle(x: x + 16, cy: 88, dir: -1)
        case .play:
            triangle(x: x + 9, cy: 88, dir: 1)
        case .pause:
            NSRect(x: x + 8, y: 84, width: 3, height: 8).fill()
            NSRect(x: x + 13, y: 84, width: 3, height: 8).fill()
        case .stop:
            NSRect(x: x + 8, y: 84, width: 8, height: 8).fill()
        case .next:
            triangle(x: x + 8, cy: 88, dir: 1)
            NSRect(x: x + 16, y: 84, width: 1, height: 8).fill()
        }
    }

    private func triangle(x: CGFloat, cy: CGFloat, dir: CGFloat) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: cy - 4))
        path.line(to: NSPoint(x: x + 7 * dir, y: cy))
        path.line(to: NSPoint(x: x, y: cy + 4))
        path.close()
        path.fill()
    }

    private func drawVolume(_ model: TransportModel) {
        let p = controller.palette
        PixelFont.draw("VOL", at: NSPoint(x: 154, y: 78), color: p.muted, size: 7)
        fill(NSRect(x: 154, y: 88, width: 70, height: 6), p.panel)
        stroke(NSRect(x: 154, y: 88, width: 70, height: 6), p.line)
        fill(NSRect(x: 155, y: 89, width: 68 * CGFloat(model.volume), height: 4), p.ok)
        fill(NSRect(x: 154 + 66 * CGFloat(model.volume), y: 86, width: 4, height: 10), p.ink)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pt.y <= 14 {
            if hit(pt, NSRect(x: 236, y: 3, width: 16, height: 9)) {
                onAction?("shade")
                return
            }
            if hit(pt, NSRect(x: 254, y: 3, width: 16, height: 9)) {
                onAction?("close")
                return
            }
            window?.performDrag(with: event)
            return
        }
        if controller.mainShaded { return }
        pressed = hitTarget(pt)
        needsDisplay = true
        if pressed == "seek" {
            seek(to: pt)
        } else if pressed == "volume" {
            volume(to: pt)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pressed == "seek" { seek(to: pt) }
        if pressed == "volume" { volume(to: pt) }
    }

    override func mouseUp(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        defer {
            pressed = nil
            needsDisplay = true
        }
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
        let t = min(max((pt.x - 154) / 70, 0), 1)
        controller.engine.volume = Float(t)
        controller.refresh()
    }
}

final class EqualizerView: CompactChromeView {
    private let labels = ["PRE", "60", "170", "310", "600", "1K", "3K", "6K", "12K", "14K", "16K"]
    private let presets = ["Flat", "Rock", "Pop", "Jazz", "Classical", "Bass", "Treble", "Vocal", "Electronic", "Acoustic"]

    override var logicalSize: NSSize {
        NSSize(
            width: CompactMetrics.width,
            height: controller.eqShaded ? CompactMetrics.shadeHeight : CompactMetrics.height
        )
    }

    override func drawLogical() {
        let p = controller.palette
        let shaded = controller.eqShaded
        let height = shaded ? CompactMetrics.shadeHeight : CompactMetrics.height
        fill(NSRect(x: 0, y: 0, width: 275, height: height), p.canvas)
        if let sprite = p.eqSprite, !shaded {
            sprite.draw(
                in: NSRect(x: 0, y: 0, width: 275, height: 116),
                from: .zero,
                operation: .copy,
                fraction: 1,
                respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.none]
            )
        }
        stroke(NSRect(x: 0, y: 0, width: 275, height: height), p.ink)
        fill(NSRect(x: 1, y: 1, width: 273, height: 13), p.panel)
        p.line.setFill()
        NSRect(x: 1, y: 14, width: 273, height: 1).fill()
        PixelFont.draw("EQUALIZER", at: NSPoint(x: 6, y: 3), color: p.ink, size: 8)
        button("shade", rect: NSRect(x: 236, y: 3, width: 16, height: 9), label: shaded ? "□" : "–", fillColor: p.panel, ink: p.ink)
        button("close", rect: NSRect(x: 254, y: 3, width: 16, height: 9), label: "×", fillColor: p.panel, ink: p.ink)
        if shaded { return }

        button("eqon", rect: NSRect(x: 168, y: 3, width: 22, height: 9), label: "ON", fillColor: p.ok, ink: p.ink, active: controller.engine.eqEnabled)
        button("preset", rect: NSRect(x: 192, y: 3, width: 28, height: 9), label: "PRE", fillColor: p.panel, ink: p.ink)

        var values = [controller.engine.preampDb]
        for i in 0..<10 {
            values.append(controller.engine.eqBand(i))
        }
        for (i, label) in labels.enumerated() {
            let x = CGFloat(10 + i * 24)
            drawSlider(x: x, db: values[i])
            let tw = PixelFont.width(label, size: 6)
            PixelFont.draw(label, at: NSPoint(x: x + (14 - tw) / 2, y: 97), color: p.muted, size: 6)
        }
        drawCurve(values)
    }

    private func drawSlider(x: CGFloat, db: Float) {
        let p = controller.palette
        fill(NSRect(x: x + 5, y: 22, width: 4, height: 70), p.panel)
        stroke(NSRect(x: x + 5, y: 22, width: 4, height: 70), p.line)
        let t = CGFloat((db + 12) / 24).clamped(to: 0...1)
        let knobY = 22 + (1 - t) * 62
        let mid: CGFloat = 57
        if knobY + 4 < mid {
            fill(NSRect(x: x + 6, y: knobY + 4, width: 2, height: mid - (knobY + 4)), p.ok)
        } else {
            fill(NSRect(x: x + 6, y: mid, width: 2, height: knobY + 4 - mid), p.accent)
        }
        fill(NSRect(x: x, y: knobY, width: 14, height: 8), p.ink)
        fill(NSRect(x: x + 1, y: knobY + 1, width: 12, height: 6), p.canvas)
    }

    private func drawCurve(_ values: [Float]) {
        let p = controller.palette
        p.ok.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1
        for i in 1..<values.count {
            let x = CGFloat(10 + i * 24) + 7
            let t = CGFloat((values[i] + 12) / 24).clamped(to: 0...1)
            let y = 22 + (1 - t) * 62 + 4
            if i == 1 {
                path.move(to: NSPoint(x: x, y: y))
            } else {
                path.line(to: NSPoint(x: x, y: y))
            }
        }
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pt.y <= 14 {
            if hit(pt, NSRect(x: 168, y: 3, width: 22, height: 9)) {
                onAction?("eqon")
                return
            }
            if hit(pt, NSRect(x: 192, y: 3, width: 28, height: 9)) {
                showPresets()
                return
            }
            if hit(pt, NSRect(x: 236, y: 3, width: 16, height: 9)) {
                onAction?("shade")
                return
            }
            if hit(pt, NSRect(x: 254, y: 3, width: 16, height: 9)) {
                onAction?("close")
                return
            }
            window?.performDrag(with: event)
            return
        }
        if controller.eqShaded { return }
        applySlider(pt)
    }

    override func mouseDragged(with event: NSEvent) {
        applySlider(logicalPoint(from: event))
    }

    private func applySlider(_ pt: NSPoint) {
        guard pt.y >= 22, pt.y <= 92 else { return }
        for i in 0..<11 {
            let x = CGFloat(10 + i * 24)
            if pt.x >= x - 2, pt.x <= x + 16 {
                let t = 1 - min(max((pt.y - 22) / 70, 0), 1)
                let db = Float(t * 24 - 12)
                if i == 0 {
                    controller.engine.preampDb = db
                } else {
                    controller.engine.setEqBand(i - 1, db: db)
                }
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
        menu.popUp(positioning: nil, at: NSPoint(x: 192, y: 14), in: self)
    }

    @objc private func pickPreset(_ sender: NSMenuItem) {
        _ = controller.engine.applyPreset(sender.title)
        controller.refresh()
    }
}

final class PlaylistView: CompactChromeView {
    override var logicalSize: NSSize {
        NSSize(
            width: CompactMetrics.width,
            height: controller.playlistShaded ? CompactMetrics.shadeHeight : controller.playlistHeight
        )
    }

    override func drawLogical() {
        let p = controller.palette
        let model = controller.model
        let shaded = controller.playlistShaded
        let height = shaded ? CompactMetrics.shadeHeight : controller.playlistHeight
        fill(NSRect(x: 0, y: 0, width: 275, height: height), p.canvas)
        stroke(NSRect(x: 0, y: 0, width: 275, height: height), p.ink)
        fill(NSRect(x: 1, y: 1, width: 273, height: 13), p.panel)
        p.line.setFill()
        NSRect(x: 1, y: 14, width: 273, height: 1).fill()
        PixelFont.draw("PLAYLIST", at: NSPoint(x: 6, y: 3), color: p.ink, size: 8)
        let countLabel = "\(model.rows.count) ITEMS"
        PixelFont.draw(countLabel, at: NSPoint(x: 168, y: 3), color: p.muted, size: 7)
        button("shade", rect: NSRect(x: 236, y: 3, width: 16, height: 9), label: shaded ? "□" : "–", fillColor: p.panel, ink: p.ink)
        button("close", rect: NSRect(x: 254, y: 3, width: 16, height: 9), label: "×", fillColor: p.panel, ink: p.ink)
        if shaded { return }

        let listHeight = height - 44
        fill(NSRect(x: 6, y: 18, width: 263, height: listHeight), p.playlistBg)
        stroke(NSRect(x: 6, y: 18, width: 263, height: listHeight), p.line)

        if model.rows.isEmpty {
            PixelFont.draw("DROP FILES OR PRESS OPEN", at: NSPoint(x: 16, y: 28), color: p.muted, size: 8)
        } else {
            let visible = Int((listHeight - 4) / CompactMetrics.playlistRow)
            for i in 0..<min(visible, model.rows.count) {
                let y = 20 + CGFloat(i) * CompactMetrics.playlistRow
                let selected = i == (model.selectedIndex ?? -1)
                let current = i == (model.currentIndex ?? -1)
                if selected {
                    fill(NSRect(x: 7, y: y, width: 261, height: 12), p.playlistSelected)
                }
                let title = "\(i + 1). \(model.rows[i].title.uppercased())"
                let color = selected || current ? p.playlistCurrent : p.playlistNormal
                PixelFont.draw(clip(title, 28), at: NSPoint(x: 12, y: y + 2), color: color, size: 7)
            }
        }

        p.line.setFill()
        NSRect(x: 1, y: height - 22, width: 273, height: 1).fill()
        button("add", rect: NSRect(x: 8, y: height - 18, width: 28, height: 12), label: "ADD", fillColor: p.panel, ink: p.ink)
        button("rem", rect: NSRect(x: 40, y: height - 18, width: 28, height: 12), label: "REM", fillColor: p.panel, ink: p.ink)
        button("clear", rect: NSRect(x: 72, y: height - 18, width: 36, height: 12), label: "CLEAR", fillColor: p.panel, ink: p.ink)
        let total = model.durationSecs.map(formatClock) ?? "--:--"
        PixelFont.draw(total, at: NSPoint(x: 220, y: height - 16), color: p.ok, size: 8)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = logicalPoint(from: event)
        if pt.y <= 14 {
            if hit(pt, NSRect(x: 236, y: 3, width: 16, height: 9)) {
                onAction?("shade")
                return
            }
            if hit(pt, NSRect(x: 254, y: 3, width: 16, height: 9)) {
                onAction?("close")
                return
            }
            window?.performDrag(with: event)
            return
        }
        if controller.playlistShaded { return }
        let height = controller.playlistHeight
        if hit(pt, NSRect(x: 8, y: height - 18, width: 28, height: 12)) {
            onAction?("add")
            return
        }
        if hit(pt, NSRect(x: 40, y: height - 18, width: 28, height: 12)) {
            onAction?("rem")
            return
        }
        if hit(pt, NSRect(x: 72, y: height - 18, width: 36, height: 12)) {
            onAction?("clear")
            return
        }
        if pt.y >= 18, pt.y <= height - 24 {
            let index = Int((pt.y - 20) / CompactMetrics.playlistRow)
            if controller.model.rows.indices.contains(index) {
                controller.selectedPlaylistIndex = index
                if event.clickCount >= 2 {
                    _ = controller.engine.playlistPlay(index: index)
                }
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
            let maxIndex = max(controller.model.rows.count - 1, 0)
            controller.selectedPlaylistIndex = min(controller.selectedPlaylistIndex + 1, maxIndex)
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

private func clip(_ text: String, _ maxChars: Int) -> String {
    if text.count <= maxChars { return text }
    return String(text.prefix(maxChars - 1)) + "."
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
