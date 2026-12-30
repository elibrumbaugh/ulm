import AppKit
import UlmCore

/// Resolved colours for the active skin.
struct SkinPalette {
    var canvas: NSColor
    var panel: NSColor
    var ink: NSColor
    var muted: NSColor
    var line: NSColor
    var accent: NSColor
    var ok: NSColor
    var visBg: NSColor
    var playlistNormal: NSColor
    var playlistCurrent: NSColor
    var playlistBg: NSColor
    var playlistSelected: NSColor
    var frame: NSColor
    var tertiary: NSColor
    var key: NSColor
    var keyLine: NSColor
    var pressed: NSColor
    var visFg: NSColor
    var amber: NSColor
    var name: String
    var isClassic: Bool
    var mainSprite: NSImage?
    var eqSprite: NSImage?
    var playlistSprite: NSImage?

    static let studioFallback = SkinPalette(
        canvas: hex(0xF3F1EC),
        panel: hex(0xEAE7E0),
        ink: hex(0x1A1A1A),
        muted: hex(0x5C5953),
        line: hex(0xD4CFC5),
        accent: hex(0xD94E1F),
        ok: hex(0x2F7D57),
        visBg: hex(0x111111),
        playlistNormal: hex(0xC8C4BA),
        playlistCurrent: hex(0xF3F1EC),
        playlistBg: hex(0x0E0E0E),
        playlistSelected: hex(0x2A2A2A),
        frame: hex(0xC0BAB0),
        tertiary: hex(0x6B6760),
        key: hex(0xF7F5F0),
        keyLine: hex(0xC2BCB1),
        pressed: hex(0xDBD6CC),
        visFg: hex(0xE8E4DC),
        amber: hex(0xD94E1F),
        name: "Ulm Studio",
        isClassic: false,
        mainSprite: nil,
        eqSprite: nil,
        playlistSprite: nil
    )

    static func load(path: String) -> SkinPalette? {
        guard let handle = UlmSkinHandle(path: path) else { return nil }
        func color(_ token: Int32) -> NSColor {
            let rgb = handle.rgb(token)
            return NSColor(
                srgbRed: CGFloat(rgb.0) / 255,
                green: CGFloat(rgb.1) / 255,
                blue: CGFloat(rgb.2) / 255,
                alpha: 1
            )
        }
        var palette = SkinPalette(
            canvas: color(0),
            panel: color(1),
            ink: color(2),
            muted: color(3),
            line: color(4),
            accent: color(5),
            ok: color(6),
            visBg: color(7),
            playlistNormal: color(8),
            playlistCurrent: color(9),
            playlistBg: color(10),
            playlistSelected: color(11),
            frame: color(12),
            tertiary: color(13),
            key: color(14),
            keyLine: color(15),
            pressed: color(16),
            visFg: color(17),
            amber: color(18),
            name: handle.name,
            isClassic: handle.isClassic,
            mainSprite: spriteImage(handle, "main.bmp"),
            eqSprite: spriteImage(handle, "eqmain.bmp"),
            playlistSprite: spriteImage(handle, "pledit.bmp")
        )
        if palette.name.isEmpty {
            palette.name = handle.isClassic ? "User skin" : "Ulm Studio"
        }
        return palette
    }
}

private func hex(_ value: Int) -> NSColor {
    NSColor(
        srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
        green: CGFloat((value >> 8) & 0xFF) / 255,
        blue: CGFloat(value & 0xFF) / 255,
        alpha: 1
    )
}

private func spriteImage(_ handle: UlmSkinHandle, _ name: String) -> NSImage? {
    guard handle.hasSprite(name) else { return nil }
    let size = handle.spriteSize(name)
    let rgba = handle.spriteRGBA(name)
    let width = Int(size.0)
    let height = Int(size.1)
    guard width > 0, height > 0, rgba.count >= width * height * 4 else { return nil }
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: width * 4,
        bitsPerPixel: 32
    ) else { return nil }
    rgba.withUnsafeBytes { src in
        if let dest = rep.bitmapData, let base = src.baseAddress {
            dest.update(from: base.assumingMemoryBound(to: UInt8.self), count: width * height * 4)
        }
    }
    let image = NSImage(size: NSSize(width: width, height: height))
    image.addRepresentation(rep)
    return image
}

/// Snaps drawing to the backing-pixel grid while a compact view is painting
/// at a fractional window scale.
enum PixelSnap {
    static var enabled = false
    static var backing: CGFloat = 1

    static func align(_ value: CGFloat) -> CGFloat {
        guard enabled else { return value }
        let scale = max(backing, 1)
        return (value * scale).rounded() / scale
    }

    static func align(_ point: NSPoint) -> NSPoint {
        NSPoint(x: align(point.x), y: align(point.y))
    }

    static func align(_ rect: NSRect) -> NSRect {
        guard enabled else { return rect }
        let x0 = align(rect.minX)
        let y0 = align(rect.minY)
        let x1 = align(rect.maxX)
        let y1 = align(rect.maxY)
        let pixel = 1 / max(backing, 1)
        return NSRect(
            x: x0,
            y: y0,
            width: max(rect.width > 0 ? pixel : 0, x1 - x0),
            height: max(rect.height > 0 ? pixel : 0, y1 - y0)
        )
    }

    static func with(backing: CGFloat, enabled: Bool, _ body: () -> Void) {
        let previousEnabled = self.enabled
        let previousBacking = self.backing
        self.enabled = enabled
        self.backing = max(backing, 1)
        body()
        self.enabled = previousEnabled
        self.backing = previousBacking
    }
}

enum StudioType {
    static func font(size: CGFloat, weight: NSFont.Weight = .medium, digits: Bool = false) -> NSFont {
        if digits {
            return NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func draw(
        _ text: String,
        at point: NSPoint,
        color: NSColor,
        size: CGFloat,
        weight: NSFont.Weight = .medium,
        digits: Bool = false,
        tracking: CGFloat = 0
    ) {
        let attrs = attributes(color: color, size: size, weight: weight, digits: digits, tracking: tracking)
        (text as NSString).draw(at: PixelSnap.align(point), withAttributes: attrs)
    }

    static func drawCentered(
        _ text: String,
        in rect: NSRect,
        color: NSColor,
        size: CGFloat,
        weight: NSFont.Weight = .medium,
        digits: Bool = false
    ) {
        let attrs = attributes(color: color, size: size, weight: weight, digits: digits, tracking: 0)
        let textSize = (text as NSString).size(withAttributes: attrs)
        let point = NSPoint(
            x: rect.midX - textSize.width / 2,
            y: rect.midY - textSize.height / 2
        )
        (text as NSString).draw(at: PixelSnap.align(point), withAttributes: attrs)
    }

    static func width(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight = .medium,
        digits: Bool = false,
        tracking: CGFloat = 0
    ) -> CGFloat {
        (text as NSString).size(
            withAttributes: attributes(
                color: .black,
                size: size,
                weight: weight,
                digits: digits,
                tracking: tracking
            )
        ).width
    }

    static func drawRight(
        _ text: String,
        right: CGFloat,
        y: CGFloat,
        color: NSColor,
        size: CGFloat,
        weight: NSFont.Weight = .medium,
        digits: Bool = false
    ) {
        let w = width(text, size: size, weight: weight, digits: digits)
        draw(text, at: NSPoint(x: PixelSnap.align(right - w), y: y), color: color, size: size, weight: weight, digits: digits)
    }

    static func ellipsize(_ text: String, maxWidth: CGFloat, size: CGFloat, weight: NSFont.Weight = .medium) -> String {
        if width(text, size: size, weight: weight) <= maxWidth {
            return text
        }
        var clipped = text
        while clipped.count > 1 {
            clipped.removeLast()
            let candidate = clipped + "…"
            if width(candidate, size: size, weight: weight) <= maxWidth {
                return candidate
            }
        }
        return "…"
    }

    private static func attributes(
        color: NSColor,
        size: CGFloat,
        weight: NSFont.Weight,
        digits: Bool,
        tracking: CGFloat
    ) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font(size: size, weight: weight, digits: digits),
            .foregroundColor: color,
        ]
        if tracking != 0 {
            attrs[.kern] = tracking
        }
        return attrs
    }
}

enum PixelFont {
    static func draw(
        _ text: String,
        at point: NSPoint,
        color: NSColor,
        size: CGFloat = 8
    ) {
        StudioType.draw(text, at: point, color: color, size: size, digits: true)
    }

    static func width(_ text: String, size: CGFloat = 8) -> CGFloat {
        StudioType.width(text, size: size, digits: true)
    }
}

func fill(_ rect: NSRect, _ color: NSColor) {
    color.setFill()
    PixelSnap.align(rect).fill()
}

func stroke(_ rect: NSRect, _ color: NSColor, width: CGFloat = 1) {
    color.setStroke()
    let aligned = PixelSnap.align(rect)
    let path = NSBezierPath(rect: aligned.insetBy(dx: width / 2, dy: width / 2))
    path.lineWidth = width
    path.stroke()
}

func fillRound(_ rect: NSRect, _ color: NSColor, radius: CGFloat) {
    color.setFill()
    let aligned = PixelSnap.align(rect)
    NSBezierPath(roundedRect: aligned, xRadius: radius, yRadius: radius).fill()
}

func strokeRound(_ rect: NSRect, _ color: NSColor, radius: CGFloat, width: CGFloat) {
    color.setStroke()
    let aligned = PixelSnap.align(rect)
    let path = NSBezierPath(
        roundedRect: aligned.insetBy(dx: width / 2, dy: width / 2),
        xRadius: radius,
        yRadius: radius
    )
    path.lineWidth = width
    path.stroke()
}
