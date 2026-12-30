import AppKit
import QuartzCore
import UlmCore

/// Shared motion tokens. Braun restraint: quick, interruptible, no bounce.
enum MotionTokens {
    static let towerToMini: TimeInterval = 0.24
    static let miniToTower: TimeInterval = 0.26
    static let layoutMorph: TimeInterval = 0.20
    static let outgoingFade: TimeInterval = 0.09
    static let hoverIntent: TimeInterval = 0.08
    static let hoverIn: TimeInterval = 0.15
    static let hoverOut: TimeInterval = 0.12
    static let hoverSettle: CGFloat = 4
    static let keyPress: TimeInterval = 0.10
    static let keyPressScale: CGFloat = 0.97
    static let glyphCrossfade: TimeInterval = 0.15
    static let trackCrossfade: TimeInterval = 0.20
    static let trackRapidThreshold: TimeInterval = 0.40
    static let reduceMotionFade: TimeInterval = 0.15
    static let incomingScale: CGFloat = 0.98
    static let morphBlur: CGFloat = 2
    static let overlayShadowPad: CGFloat = 36

    /// Ease-in-out cubic-bezier(0.645, 0.045, 0.355, 1).
    static let morphTiming = CAMediaTimingFunction(controlPoints: 0.645, 0.045, 0.355, 1)
    /// Ease-out cubic-bezier(0.23, 1, 0.32, 1).
    static let contentTiming = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)

    static func towerDuration(enteringMini: Bool, keyboard: Bool, reduceMotion: Bool) -> TimeInterval {
        if keyboard { return 0 }
        if reduceMotion { return reduceMotionFade }
        return enteringMini ? towerToMini : miniToTower
    }

    static func layoutDuration(keyboard: Bool, reduceMotion: Bool) -> TimeInterval {
        if keyboard { return 0 }
        if reduceMotion { return reduceMotionFade }
        return layoutMorph
    }

    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    static var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    static var keyboardEvent: Bool {
        guard let type = NSApp.currentEvent?.type else { return false }
        return type == .keyDown || type == .keyUp
    }
}

extension LogicalRect {
    init(_ rect: NSRect) {
        self.init(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width), height: Double(rect.size.height))
    }

    var nsRect: NSRect {
        NSRect(x: x, y: y, width: width, height: height)
    }
}
