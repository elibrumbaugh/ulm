import AppKit

/// Original procedural covers for Mini snapshots. Not album art from any catalogue.
enum MiniDemoArt {
    struct Cover {
        var image: NSImage
        var title: String
        var artist: String
    }

    static let covers: [Cover] = [
        Cover(image: bauhaus(), title: "Night Grid", artist: "Lumen Park"),
        Cover(image: swissPoster(), title: "Paper Radio", artist: "Ada Voss"),
        Cover(image: halftone(), title: "Low Tide Study", artist: "Mira Chen"),
        Cover(image: darkMoody(), title: "After the Relay", artist: "Ivo Marin"),
        Cover(image: brightField(), title: "Citrus Line", artist: "North Hall"),
        Cover(image: typographic(), title: "Soft Machines for Leaving", artist: "Sable Quartet"),
    ]

    static func cover(at index: Int) -> Cover {
        covers[index % covers.count]
    }

    private static func canvas(_ draw: (CGFloat) -> Void) -> NSImage {
        let side: CGFloat = 480
        let image = NSImage(size: NSSize(width: side, height: side))
        image.lockFocus()
        draw(side)
        image.unlockFocus()
        return image
    }

    private static func fill(_ rect: NSRect, _ color: NSColor) {
        color.setFill()
        rect.fill()
    }

    /// Bauhaus blocks: cobalt field, vermilion disc, black bar, ochre square.
    private static func bauhaus() -> NSImage {
        canvas { side in
            fill(NSRect(x: 0, y: 0, width: side, height: side), ns(28, 62, 122))
            fill(NSRect(x: 0, y: 0, width: side * 0.38, height: side), ns(236, 214, 92))
            ns(228, 60, 25).setFill()
            NSBezierPath(ovalIn: NSRect(x: side * 0.42, y: side * 0.28, width: side * 0.42, height: side * 0.42)).fill()
            fill(NSRect(x: 0, y: side * 0.72, width: side, height: side * 0.10), ns(18, 18, 18))
            fill(NSRect(x: side * 0.62, y: 0, width: side * 0.12, height: side * 0.72), ns(245, 242, 234))
        }
    }

    /// Swiss poster: cream ground, tight grid, one red rule, stacked type.
    private static func swissPoster() -> NSImage {
        canvas { side in
            fill(NSRect(x: 0, y: 0, width: side, height: side), ns(242, 238, 230))
            ns(28, 28, 28).setStroke()
            let grid = NSBezierPath()
            grid.lineWidth = 1
            for i in 1..<6 {
                let p = side * CGFloat(i) / 6
                grid.move(to: NSPoint(x: p, y: 24))
                grid.line(to: NSPoint(x: p, y: side - 24))
                grid.move(to: NSPoint(x: 24, y: p))
                grid.line(to: NSPoint(x: side - 24, y: p))
            }
            grid.stroke()
            fill(NSRect(x: 36, y: side * 0.58, width: side - 72, height: 10), ns(228, 60, 25))
            drawCoverText("PAPER", at: NSPoint(x: 36, y: side * 0.62), size: 54, color: ns(28, 28, 28), tracking: 6)
            drawCoverText("RADIO", at: NSPoint(x: 36, y: side * 0.42), size: 54, color: ns(28, 28, 28), tracking: 6)
            drawCoverText("ADA VOSS  ·  04", at: NSPoint(x: 36, y: 40), size: 16, color: ns(90, 86, 80), tracking: 1.4)
        }
    }

    /// Photo-like warm gradient with a coarse halftone screen.
    private static func halftone() -> NSImage {
        canvas { side in
            for y in 0..<Int(side) {
                let t = CGFloat(y) / side
                let color = NSColor(
                    srgbRed: 0.18 + 0.62 * t,
                    green: 0.22 + 0.38 * t,
                    blue: 0.28 + 0.22 * (1 - t),
                    alpha: 1
                )
                fill(NSRect(x: 0, y: CGFloat(y), width: side, height: 1), color)
            }
            ns(20, 18, 16).setFill()
            let step: CGFloat = 10
            var y: CGFloat = 6
            while y < side {
                var x: CGFloat = 6
                while x < side {
                    let t = y / side
                    let radius = 1.1 + 2.8 * (1 - t)
                    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: radius, height: radius)).fill()
                    x += step
                }
                y += step
            }
            fill(NSRect(x: 0, y: 0, width: side, height: 56), ns(18, 22, 28).withAlphaComponent(0.55))
        }
    }

    /// Dark cover: near-black field, one amber slit, quiet horizon.
    private static func darkMoody() -> NSImage {
        canvas { side in
            fill(NSRect(x: 0, y: 0, width: side, height: side), ns(16, 18, 24))
            fill(NSRect(x: 0, y: side * 0.38, width: side, height: 2), ns(58, 62, 74))
            fill(NSRect(x: side * 0.18, y: side * 0.46, width: side * 0.64, height: 8), ns(214, 148, 62))
            ns(214, 148, 62).withAlphaComponent(0.18).setFill()
            NSBezierPath(ovalIn: NSRect(x: side * 0.30, y: side * 0.18, width: side * 0.40, height: side * 0.22)).fill()
            drawCoverText("AFTER", at: NSPoint(x: 36, y: side - 72), size: 22, color: ns(214, 208, 196), tracking: 4)
        }
    }

    /// Bright cover: citrus field, cobalt circle, white caption.
    private static func brightField() -> NSImage {
        canvas { side in
            fill(NSRect(x: 0, y: 0, width: side, height: side), ns(242, 196, 48))
            ns(28, 72, 168).setFill()
            NSBezierPath(ovalIn: NSRect(x: side * 0.18, y: side * 0.22, width: side * 0.64, height: side * 0.64)).fill()
            fill(NSRect(x: 0, y: 0, width: side, height: 72), ns(228, 60, 25))
            drawCoverText("CITRUS LINE", at: NSPoint(x: 28, y: 26), size: 22, color: ns(245, 242, 234), tracking: 2.2)
        }
    }

    /// Typographic cover: stacked title on warm paper, vermilion index.
    private static func typographic() -> NSImage {
        canvas { side in
            fill(NSRect(x: 0, y: 0, width: side, height: side), ns(232, 224, 214))
            fill(NSRect(x: 0, y: 0, width: 18, height: side), ns(228, 60, 25))
            drawCoverText("SOFT", at: NSPoint(x: 48, y: side * 0.62), size: 64, color: ns(56, 52, 49), tracking: 2)
            drawCoverText("MACHINES", at: NSPoint(x: 48, y: side * 0.46), size: 42, color: ns(56, 52, 49), tracking: 1.4)
            drawCoverText("FOR LEAVING", at: NSPoint(x: 48, y: side * 0.34), size: 28, color: ns(122, 112, 104), tracking: 1.6)
            drawCoverText("SABLE QUARTET", at: NSPoint(x: 48, y: 40), size: 14, color: ns(56, 52, 49), tracking: 1.8)
        }
    }

    private static func drawCoverText(_ text: String, at point: NSPoint, size: CGFloat, color: NSColor, tracking: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
            .kern: tracking,
        ]
        (text as NSString).draw(at: point, withAttributes: attrs)
    }

    private static func ns(_ r: Int, _ g: Int, _ b: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }
}
