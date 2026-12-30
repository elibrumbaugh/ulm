import AppKit
import UlmCore

/// Mini palette. Bone uses the specified Ulm plate; Charcoal inverts it.
struct MiniChrome {
    var bone: NSColor
    var ink: NSColor
    var verm: NSColor
    var rim: NSColor
    var recessed: NSColor
    var muted: NSColor
    var key: NSColor
    var overlay: NSColor
    var dark: Bool

    static let bonePlate = MiniChrome(
        bone: ns(235, 225, 217),
        ink: ns(56, 52, 49),
        verm: ns(228, 60, 25),
        rim: ns(192, 180, 168),
        recessed: ns(226, 214, 204),
        muted: ns(102, 92, 84),
        key: ns(242, 234, 227),
        overlay: NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 0.72),
        dark: false
    )

    static let charcoalPlate = MiniChrome(
        bone: ns(56, 52, 49),
        ink: ns(243, 241, 236),
        verm: ns(228, 60, 25),
        rim: ns(56, 56, 53),
        recessed: ns(20, 20, 19),
        muted: ns(168, 164, 156),
        key: ns(38, 38, 36),
        overlay: NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 0.55),
        dark: true
    )

    static func resolve(controller: PlayerController) -> MiniChrome {
        controller.settingsUsesDarkChrome ? .charcoalPlate : .bonePlate
    }
}

private func ns(_ r: Int, _ g: Int, _ b: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
}

enum MiniArt {
    static func draw(_ image: NSImage?, in rect: NSRect, chrome: MiniChrome, fraction: CGFloat = 1) {
        if let image {
            NSGraphicsContext.current?.imageInterpolation = .high
            NSGraphicsContext.current?.shouldAntialias = true
            image.draw(in: rect, from: .zero, operation: .copy, fraction: fraction, respectFlipped: true, hints: nil)
            return
        }
        drawPlaceholder(in: rect, chrome: chrome)
    }

    /// Ulm grille on the bone plate, vermilion registration dot. Never a music note.
    static func drawPlaceholder(in rect: NSRect, chrome: MiniChrome) {
        chrome.bone.setFill()
        rect.fill()
        let cols = 7
        let rows = 5
        let insetX = rect.width * 0.22
        let insetY = rect.height * 0.28
        let grid = NSRect(
            x: rect.minX + insetX,
            y: rect.minY + insetY,
            width: rect.width - insetX * 2,
            height: rect.height - insetY * 2
        )
        let dx = grid.width / CGFloat(cols - 1)
        let dy = grid.height / CGFloat(rows - 1)
        let dot = max(1.5, min(rect.width, rect.height) * 0.028)
        chrome.ink.withAlphaComponent(chrome.dark ? 0.55 : 0.42).setFill()
        for row in 0..<rows {
            for col in 0..<cols {
                let x = grid.minX + CGFloat(col) * dx - dot / 2
                let y = grid.minY + CGFloat(row) * dy - dot / 2
                NSBezierPath(ovalIn: NSRect(x: x, y: y, width: dot, height: dot)).fill()
            }
        }
        let mark = max(4, min(rect.width, rect.height) * 0.07)
        chrome.verm.setFill()
        NSBezierPath(
            ovalIn: NSRect(
                x: rect.maxX - mark - rect.width * 0.10,
                y: rect.minY + rect.height * 0.10,
                width: mark,
                height: mark
            )
        ).fill()
    }
}
