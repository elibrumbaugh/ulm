import AppKit
import QuartzCore
import UlmCore

/// Shared motion tokens. Braun restraint: quick, interruptible, no bounce.
enum MotionTokens {
    static let towerMorph: TimeInterval = 0.24
    static let keyboardMorph: TimeInterval = 0.16
    static let layoutMorph: TimeInterval = 0.20
    static let outgoingFade: TimeInterval = 0.10
    static let incomingFade: TimeInterval = 0.16
    static let hoverIntent: TimeInterval = 0.08
    static let hoverIn: TimeInterval = 0.15
    static let hoverOut: TimeInterval = 0.12
    static let hoverSettle: CGFloat = 4
    static let keyPress: TimeInterval = 0.10
    static let keyPressScale: CGFloat = 0.97
    static let glyphCrossfade: TimeInterval = 0.15
    static let trackCrossfade: TimeInterval = 0.20
    static let reduceMotionFade: TimeInterval = 0.15
    static let incomingScale: CGFloat = 0.98
    static let morphBlur: CGFloat = 2

    /// Strong ease-in-out. controlPoints 0.77, 0, 0.175, 1.
    static let easeInOut = CAMediaTimingFunction(controlPoints: 0.77, 0, 0.175, 1)
    static let easeOut = CAMediaTimingFunction(name: .easeOut)

    static func morphDuration(keyboard: Bool, reduceMotion: Bool) -> TimeInterval {
        if reduceMotion { return 0 }
        return keyboard ? keyboardMorph : towerMorph
    }

    static func layoutDuration(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0 : layoutMorph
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
