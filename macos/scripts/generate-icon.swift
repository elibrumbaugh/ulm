import AppKit
import Foundation

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

/// Draw the original Ulm app icon: bone squircle, charcoal aperture, vermilion Play.
func drawIcon(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: size * 4,
        bitsPerPixel: 32
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    ctx.setShouldAntialias(true)
    let s = CGFloat(size)
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: s, height: s).fill()

    let inset = s * 0.06
    let plate = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = plate.width * 0.223
    let platePath = NSBezierPath(roundedRect: plate, xRadius: radius, yRadius: radius)
    NSColor(srgbRed: 243 / 255, green: 241 / 255, blue: 236 / 255, alpha: 1).setFill()
    platePath.fill()
    NSColor(srgbRed: 192 / 255, green: 186 / 255, blue: 176 / 255, alpha: 1).setStroke()
    platePath.lineWidth = max(1, s / 256)
    platePath.stroke()

    let aperture = NSRect(
        x: plate.minX + plate.width * 0.12,
        y: plate.minY + plate.height * 0.46,
        width: plate.width * 0.76,
        height: plate.height * 0.34
    )
    let aperturePath = NSBezierPath(
        roundedRect: aperture,
        xRadius: s * 0.035,
        yRadius: s * 0.035
    )
    NSColor(srgbRed: 17 / 255, green: 17 / 255, blue: 17 / 255, alpha: 1).setFill()
    aperturePath.fill()
    NSColor(srgbRed: 46 / 255, green: 46 / 255, blue: 43 / 255, alpha: 1).setStroke()
    aperturePath.lineWidth = max(1, s / 512)
    aperturePath.stroke()

    NSGraphicsContext.current?.saveGraphicsState()
    aperturePath.addClip()
    if size <= 32 {
        ctx.setShouldAntialias(false)
    }
    NSColor(srgbRed: 232 / 255, green: 228 / 255, blue: 220 / 255, alpha: 1).setFill()
    let heights: [CGFloat] = [0.42, 0.76, 0.56, 0.34]
    let bars = heights.count
    let padX: CGFloat
    let playReserve: CGFloat
    let gap: CGFloat
    let barW: CGFloat
    if size <= 16 {
        padX = 1
        playReserve = 4
        gap = 1
        barW = 1
    } else if size <= 32 {
        padX = 2
        playReserve = 8
        gap = 1
        barW = 2
    } else {
        padX = aperture.width * 0.10
        playReserve = aperture.width * 0.36
        let field = aperture.width - padX - playReserve
        gap = field * 0.16
        barW = (field - gap * CGFloat(bars - 1)) / CGFloat(bars)
    }
    let padY = max(1, aperture.height * 0.12)
    let innerH = aperture.height - padY * 2
    let barRadius = size <= 32 ? 0 : min(max(s / 340, 0.4), 1.5)
    for i in 0..<bars {
        var h = innerH * heights[i]
        var x = aperture.minX + padX + CGFloat(i) * (barW + gap)
        var y = aperture.minY + padY
        var w = barW
        if size <= 32 {
            x = x.rounded()
            y = y.rounded()
            w = max(1, w.rounded())
            h = max(1, h.rounded())
        }
        let rect = NSRect(x: x, y: y, width: w, height: h)
        if barRadius > 0 {
            NSBezierPath(roundedRect: rect, xRadius: barRadius, yRadius: barRadius).fill()
        } else {
            rect.fill()
        }
    }
    NSGraphicsContext.current?.restoreGraphicsState()
    ctx.setShouldAntialias(true)

    let play = NSBezierPath()
    let cx = aperture.minX + aperture.width * (size <= 32 ? 0.78 : 0.76)
    let cy = aperture.midY
    let tri = aperture.height * (size <= 32 ? 0.32 : 0.26)
    play.move(to: NSPoint(x: cx - tri * 0.45, y: cy - tri))
    play.line(to: NSPoint(x: cx + tri * 0.85, y: cy))
    play.line(to: NSPoint(x: cx - tri * 0.45, y: cy + tri))
    play.close()
    NSColor(srgbRed: 217 / 255, green: 78 / 255, blue: 31 / 255, alpha: 1).setFill()
    play.fill()

    let deck = NSRect(
        x: plate.minX + plate.width * 0.12,
        y: plate.minY + plate.height * 0.16,
        width: plate.width * 0.76,
        height: plate.height * 0.22
    )
    NSColor(srgbRed: 234 / 255, green: 231 / 255, blue: 224 / 255, alpha: 1).setFill()
    NSBezierPath(roundedRect: deck, xRadius: s * 0.02, yRadius: s * 0.02).fill()

    let keyW = deck.width * 0.16
    let keyH = deck.height * 0.42
    let keyY = deck.midY - keyH / 2
    for i in 0..<4 {
        let x = deck.minX + deck.width * 0.08 + CGFloat(i) * (keyW + deck.width * 0.05)
        let key = NSRect(x: x, y: keyY, width: keyW, height: keyH)
        let fill = i == 1
            ? NSColor(srgbRed: 217 / 255, green: 78 / 255, blue: 31 / 255, alpha: 1)
            : NSColor(srgbRed: 247 / 255, green: 245 / 255, blue: 240 / 255, alpha: 1)
        fill.setFill()
        NSBezierPath(roundedRect: key, xRadius: s * 0.012, yRadius: s * 0.012).fill()
        NSColor(srgbRed: 194 / 255, green: 188 / 255, blue: 177 / 255, alpha: 1).setStroke()
        let stroke = NSBezierPath(roundedRect: key, xRadius: s * 0.012, yRadius: s * 0.012)
        stroke.lineWidth = max(1, s / 512)
        stroke.stroke()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func writePNG(_ rep: NSBitmapImageRep, to url: URL) throws {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "UlmIcon", code: 1)
    }
    try data.write(to: url)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("usage: generate-icon.swift <output-dir>\n", stderr)
    exit(1)
}
let out = URL(fileURLWithPath: args[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let iconset = out.appendingPathComponent("Ulm.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]
for (name, size) in sizes {
    try writePNG(drawIcon(size: size), to: iconset.appendingPathComponent(name))
}
try writePNG(drawIcon(size: 512), to: out.appendingPathComponent("icon-preview.png"))
print(iconset.path)
