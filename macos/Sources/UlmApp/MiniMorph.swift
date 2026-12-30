import AppKit
import QuartzCore

/// GPU morph. Snapshots ride CALayers in a transparent overlay; the real
/// window frame is committed once at the end.
final class MiniMorph {
    private var overlay: NSPanel?
    private var host: NSView?
    private var shape: CALayer?
    private var clip: CALayer?
    private var outgoing: CALayer?
    private var incoming: CALayer?
    private var generation = 0
    private var completion: (() -> Void)?
    private var targetScreen = NSRect.zero
    private var targetRadius: CGFloat = 0
    private var reduceMotion = false
    private var lastOutgoing: NSImage?
    private var lastIncoming: NSImage?
    var onOverlayClick: (() -> Void)?

    var isRunning: Bool { overlay?.isVisible == true }

    func presentationScreenFrame() -> NSRect? {
        guard let overlay, let shape else { return nil }
        let layer = shape.presentation() ?? shape
        return NSRect(
            x: overlay.frame.origin.x + layer.frame.origin.x,
            y: overlay.frame.origin.y + layer.frame.origin.y,
            width: layer.frame.width,
            height: layer.frame.height
        )
    }

    func run(
        from start: NSRect,
        to end: NSRect,
        startRadius: CGFloat,
        endRadius: CGFloat,
        outgoingImage: NSImage?,
        incomingImage: NSImage?,
        duration: TimeInterval,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        completion: @escaping () -> Void
    ) {
        generation += 1
        let token = generation
        self.completion = completion
        self.reduceMotion = reduceMotion
        targetScreen = end
        targetRadius = endRadius

        if duration <= 0 && !reduceMotion {
            tearDown()
            completion()
            return
        }

        let liveStart = presentationScreenFrame() ?? start
        freezePresentation()
        ensureOverlay(covering: liveStart.union(end).union(start))
        applySnapshots(
            outgoingImage: outgoingImage ?? lastOutgoing,
            incomingImage: incomingImage ?? lastIncoming
        )
        lastOutgoing = outgoingImage ?? lastOutgoing
        lastIncoming = incomingImage ?? lastIncoming
        place(shapeAt: liveStart, radius: currentRadius() ?? startRadius)

        let fade = reduceMotion ? MotionTokens.reduceMotionFade : duration
        animate(
            to: end,
            radius: endRadius,
            duration: fade,
            reduceMotion: reduceMotion,
            reduceTransparency: reduceTransparency,
            token: token
        )
    }

    func cancel() {
        generation += 1
        completion = nil
        tearDown()
    }

    private func animate(
        to end: NSRect,
        radius: CGFloat,
        duration: TimeInterval,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        token: Int
    ) {
        guard let shape, let clip, let outgoing, let incoming, let overlay else {
            completion?()
            return
        }
        let endLocal = localRect(end, in: overlay)
        let endBounds = CGRect(origin: .zero, size: endLocal.size)
        let endPosition = CGPoint(x: endLocal.midX, y: endLocal.midY)
        let endPath = CGPath(
            roundedRect: endBounds,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.generation == token else { return }
            self.place(shapeAt: end, radius: radius)
            let done = self.completion
            self.completion = nil
            // Reveal the live glass window before the snapshot overlay goes away.
            done?()
            self.tearDown()
        }

        if reduceMotion {
            CATransaction.setDisableActions(true)
            shape.bounds = endBounds
            shape.position = endPosition
            shape.shadowPath = endPath
            clip.frame = endBounds
            clip.cornerRadius = radius
            outgoing.frame = endBounds
            incoming.frame = endBounds
            incoming.transform = CATransform3DIdentity
            CATransaction.setDisableActions(false)
            fade(outgoing, to: 0, duration: duration)
            fade(incoming, to: 1, duration: duration)
            incoming.opacity = 1
            outgoing.opacity = 0
        } else {
            animateLayer(shape, key: "bounds", to: endBounds, duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(shape, key: "position", to: endPosition, duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(shape, key: "shadowPath", to: endPath, duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(clip, key: "bounds", to: endBounds, duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(clip, key: "position", to: CGPoint(x: endBounds.midX, y: endBounds.midY), duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(clip, key: "cornerRadius", to: radius, duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(outgoing, key: "bounds", to: endBounds, duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(outgoing, key: "position", to: CGPoint(x: endBounds.midX, y: endBounds.midY), duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(incoming, key: "bounds", to: endBounds, duration: duration, timing: MotionTokens.morphTiming)
            animateLayer(incoming, key: "position", to: CGPoint(x: endBounds.midX, y: endBounds.midY), duration: duration, timing: MotionTokens.morphTiming)

            fade(outgoing, to: 0, duration: MotionTokens.outgoingFade)
            outgoing.opacity = 0

            incoming.opacity = 1
            fade(incoming, from: incoming.presentation()?.opacity ?? 0, to: 1, duration: duration, timing: MotionTokens.contentTiming)
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = incoming.presentation()?.value(forKeyPath: "transform.scale") ?? MotionTokens.incomingScale
            scale.toValue = 1
            scale.duration = duration
            scale.timingFunction = MotionTokens.contentTiming
            incoming.transform = CATransform3DIdentity
            incoming.add(scale, forKey: "incomingScale")

            if !reduceTransparency {
                applyBlur(outgoing, radius: MotionTokens.morphBlur, duration: duration)
                applyBlur(incoming, radius: MotionTokens.morphBlur, duration: duration)
            } else {
                outgoing.filters = nil
                incoming.filters = nil
            }
        }

        shape.bounds = endBounds
        shape.position = endPosition
        shape.shadowPath = endPath
        clip.bounds = endBounds
        clip.position = CGPoint(x: endBounds.midX, y: endBounds.midY)
        clip.cornerRadius = radius
        outgoing.bounds = endBounds
        outgoing.position = CGPoint(x: endBounds.midX, y: endBounds.midY)
        incoming.bounds = endBounds
        incoming.position = CGPoint(x: endBounds.midX, y: endBounds.midY)
        CATransaction.commit()
    }

    private func fade(
        _ layer: CALayer,
        from: Float? = nil,
        to: Float,
        duration: TimeInterval,
        timing: CAMediaTimingFunction = MotionTokens.contentTiming
    ) {
        let anim = CABasicAnimation(keyPath: "opacity")
        anim.fromValue = from ?? layer.presentation()?.opacity ?? layer.opacity
        anim.toValue = to
        anim.duration = duration
        anim.timingFunction = timing
        layer.add(anim, forKey: "fade")
    }

    private func animateLayer(
        _ layer: CALayer,
        key: String,
        to: Any,
        duration: TimeInterval,
        timing: CAMediaTimingFunction
    ) {
        let anim = CABasicAnimation(keyPath: key)
        anim.fromValue = layer.presentation()?.value(forKey: key) ?? layer.value(forKey: key)
        anim.toValue = to
        anim.duration = duration
        anim.timingFunction = timing
        layer.add(anim, forKey: key)
    }

    private func applyBlur(_ layer: CALayer, radius: CGFloat, duration: TimeInterval) {
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return }
        filter.name = "ulmBlur"
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        layer.filters = [filter]
        let anim = CABasicAnimation(keyPath: "filters.ulmBlur.inputRadius")
        anim.fromValue = radius
        anim.toValue = 0
        anim.duration = duration
        anim.timingFunction = MotionTokens.contentTiming
        layer.add(anim, forKey: "blur")
    }

    private func freezePresentation() {
        guard let shape, let clip, let outgoing, let incoming else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let presented = shape.presentation() {
            shape.bounds = presented.bounds
            shape.position = presented.position
            shape.shadowPath = presented.shadowPath
        }
        if let presented = clip.presentation() {
            clip.bounds = presented.bounds
            clip.position = presented.position
            clip.cornerRadius = presented.cornerRadius
        }
        if let presented = outgoing.presentation() {
            outgoing.opacity = presented.opacity
            outgoing.bounds = presented.bounds
            outgoing.position = presented.position
        }
        if let presented = incoming.presentation() {
            incoming.opacity = presented.opacity
            incoming.bounds = presented.bounds
            incoming.position = presented.position
            incoming.transform = presented.transform
        }
        shape.removeAllAnimations()
        clip.removeAllAnimations()
        outgoing.removeAllAnimations()
        incoming.removeAllAnimations()
        CATransaction.commit()
    }

    private func ensureOverlay(covering union: NSRect) {
        let pad = MotionTokens.overlayShadowPad
        let frame = union.insetBy(dx: -pad, dy: -pad)
        if overlay == nil {
            let panel = MiniMorphOverlayPanel(
                contentRect: frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            panel.ignoresMouseEvents = false
            panel.animationBehavior = .none
            let view = MiniMorphOverlayView(frame: NSRect(origin: .zero, size: frame.size))
            view.wantsLayer = true
            view.layerUsesCoreImageFilters = true
            view.layer?.backgroundColor = NSColor.clear.cgColor
            view.onClick = { [weak self] in self?.onOverlayClick?() }
            panel.contentView = view
            overlay = panel
            host = view

            let shape = CALayer()
            shape.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            shape.shadowOpacity = 0.28
            shape.shadowRadius = 14
            shape.shadowOffset = CGSize(width: 0, height: -3)
            shape.shadowColor = NSColor.black.cgColor
            shape.masksToBounds = false

            let clip = CALayer()
            clip.masksToBounds = true
            clip.cornerCurve = .continuous
            clip.anchorPoint = CGPoint(x: 0.5, y: 0.5)

            let outgoing = snapshotLayer()
            let incoming = snapshotLayer()
            incoming.opacity = 0
            incoming.transform = CATransform3DMakeScale(MotionTokens.incomingScale, MotionTokens.incomingScale, 1)

            clip.addSublayer(outgoing)
            clip.addSublayer(incoming)
            shape.addSublayer(clip)
            view.layer?.addSublayer(shape)
            self.shape = shape
            self.clip = clip
            self.outgoing = outgoing
            self.incoming = incoming
        } else if overlay?.frame != frame {
            overlay?.setFrame(frame, display: false)
            host?.frame = NSRect(origin: .zero, size: frame.size)
        }
        overlay?.orderFrontRegardless()
    }

    private func snapshotLayer() -> CALayer {
        let layer = CALayer()
        layer.contentsGravity = .resizeAspectFill
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.masksToBounds = true
        return layer
    }

    private func applySnapshots(outgoingImage: NSImage?, incomingImage: NSImage?) {
        outgoing?.contents = cgImage(outgoingImage)
        incoming?.contents = cgImage(incomingImage)
        let scale = overlay?.backingScaleFactor ?? 2
        outgoing?.contentsScale = scale
        incoming?.contentsScale = scale
        if outgoing?.opacity == 0 { outgoing?.opacity = 1 }
    }

    private func cgImage(_ image: NSImage?) -> CGImage? {
        guard let image else { return nil }
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private func place(shapeAt screen: NSRect, radius: CGFloat) {
        guard let overlay, let shape, let clip, let outgoing, let incoming else { return }
        let local = localRect(screen, in: overlay)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.bounds = CGRect(origin: .zero, size: local.size)
        shape.position = CGPoint(x: local.midX, y: local.midY)
        shape.shadowPath = CGPath(
            roundedRect: shape.bounds,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
        clip.bounds = shape.bounds
        clip.position = CGPoint(x: shape.bounds.midX, y: shape.bounds.midY)
        clip.cornerRadius = radius
        outgoing.bounds = shape.bounds
        outgoing.position = clip.position
        incoming.bounds = shape.bounds
        incoming.position = clip.position
        CATransaction.commit()
    }

    private func localRect(_ screen: NSRect, in overlay: NSWindow) -> CGRect {
        CGRect(
            x: screen.origin.x - overlay.frame.origin.x,
            y: screen.origin.y - overlay.frame.origin.y,
            width: screen.width,
            height: screen.height
        )
    }

    private func currentRadius() -> CGFloat? {
        clip?.presentation()?.cornerRadius ?? clip?.cornerRadius
    }

    private func tearDown() {
        overlay?.orderOut(nil)
        overlay = nil
        host = nil
        shape = nil
        clip = nil
        outgoing = nil
        incoming = nil
    }
}

private final class MiniMorphOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class MiniMorphOverlayView: NSView {
    var onClick: (() -> Void)?
    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

enum MiniCapture {
    static func image(of window: NSWindow?) -> NSImage? {
        guard let window, let view = window.contentView else { return nil }
        return image(of: view)
    }

    static func image(of view: NSView) -> NSImage? {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    static func unionFrame(_ windows: [NSWindow?]) -> NSRect? {
        let frames = windows.compactMap { window -> NSRect? in
            guard let window, window.isVisible else { return nil }
            return window.frame
        }
        guard var union = frames.first else { return nil }
        for frame in frames.dropFirst() {
            union = union.union(frame)
        }
        return union
    }

    static func composite(windows: [NSWindow?]) -> (image: NSImage, frame: NSRect)? {
        guard let union = unionFrame(windows) else { return nil }
        let compositeImage = NSImage(size: union.size)
        compositeImage.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: union.size).fill()
        for window in windows {
            guard let window, window.isVisible, let shot = image(of: window) else { continue }
            let dest = NSRect(
                x: window.frame.origin.x - union.origin.x,
                y: window.frame.origin.y - union.origin.y,
                width: window.frame.width,
                height: window.frame.height
            )
            shot.draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1)
        }
        compositeImage.unlockFocus()
        return (compositeImage, union)
    }
}
