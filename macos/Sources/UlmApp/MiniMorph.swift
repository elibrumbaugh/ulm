import AppKit
import QuartzCore
import UlmCore

/// Interruptible window-frame morph. A new request retargets from the live frame.
final class MiniMorph {
    private var motion: MiniMotionRetarget?
    private var generation = 0

    var isRunning: Bool { motion?.running ?? false }

    func animate(
        window: NSWindow,
        to target: NSRect,
        duration: TimeInterval,
        reduceMotion: Bool,
        completion: @escaping () -> Void
    ) {
        let live = LogicalRect(window.frame)
        let next = LogicalRect(target)
        if motion == nil {
            motion = MiniMotionRetarget(frame: live)
        }
        generation = motion?.retarget(from: live, to: next) ?? 0
        let token = generation

        if reduceMotion || duration <= 0 {
            window.setFrame(target, display: true)
            window.invalidateShadow()
            motion?.present(next, generation: token)
            completion()
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = MotionTokens.easeInOut
            context.allowsImplicitAnimation = true
            window.animator().setFrame(target, display: true)
        }, completionHandler: { [weak self] in
            guard let self, self.generation == token else { return }
            window.setFrame(target, display: true)
            window.invalidateShadow()
            self.motion?.present(next, generation: token)
            completion()
        })
    }
}

enum MiniCapture {
    static func image(of window: NSWindow?) -> NSImage? {
        guard let window, let view = window.contentView else { return nil }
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
}
