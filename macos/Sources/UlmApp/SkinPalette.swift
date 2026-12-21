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
    var name: String
    var isClassic: Bool
    var mainSprite: NSImage?
    var eqSprite: NSImage?
    var playlistSprite: NSImage?

    static let studioFallback = SkinPalette(
        canvas: NSColor(srgbRed: 200 / 255, green: 195 / 255, blue: 184 / 255, alpha: 1),
        panel: NSColor(srgbRed: 183 / 255, green: 178 / 255, blue: 168 / 255, alpha: 1),
        ink: NSColor(srgbRed: 42 / 255, green: 41 / 255, blue: 38 / 255, alpha: 1),
        muted: NSColor(srgbRed: 107 / 255, green: 103 / 255, blue: 95 / 255, alpha: 1),
        line: NSColor(srgbRed: 156 / 255, green: 151 / 255, blue: 141 / 255, alpha: 1),
        accent: NSColor(srgbRed: 217 / 255, green: 120 / 255, blue: 46 / 255, alpha: 1),
        ok: NSColor(srgbRed: 61 / 255, green: 138 / 255, blue: 88 / 255, alpha: 1),
        visBg: NSColor(srgbRed: 36 / 255, green: 35 / 255, blue: 32 / 255, alpha: 1),
        playlistNormal: NSColor(srgbRed: 200 / 255, green: 196 / 255, blue: 186 / 255, alpha: 1),
        playlistCurrent: .white,
        playlistBg: NSColor(srgbRed: 30 / 255, green: 30 / 255, blue: 28 / 255, alpha: 1),
        playlistSelected: NSColor(srgbRed: 61 / 255, green: 138 / 255, blue: 88 / 255, alpha: 1),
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

enum PixelFont {
    static func draw(
        _ text: String,
        at point: NSPoint,
        color: NSColor,
        size: CGFloat = 8
    ) {
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
        ]
        (text as NSString).draw(at: point, withAttributes: attrs)
    }

    static func width(_ text: String, size: CGFloat = 8) -> CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .medium)
        return (text as NSString).size(withAttributes: [.font: font]).width
    }
}

func fill(_ rect: NSRect, _ color: NSColor) {
    color.setFill()
    rect.fill()
}

func stroke(_ rect: NSRect, _ color: NSColor) {
    color.setStroke()
    let path = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
    path.lineWidth = 1
    path.stroke()
}
