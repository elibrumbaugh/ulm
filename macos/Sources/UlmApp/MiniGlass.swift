import AppKit
import UlmCore

/// System glass for Mini. Falls back to visual effect, then to the opaque skin.
enum MiniGlass {
    /// `--snapshot` cannot cache live glass, so Mini proofs use the opaque skin.
    static var snapshotCapture = false

    static func makeHost(chrome: NSView, size: MiniSize, dark: Bool) -> NSView {
        let radius = CGFloat(miniCornerRadius(size: size))
        if snapshotCapture || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            return opaqueHost(chrome: chrome, radius: radius, dark: dark)
        }
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: chrome.bounds)
            glass.cornerRadius = radius
            glass.tintColor = skinFill(dark: dark).withAlphaComponent(dark ? 0.28 : 0.22)
            chrome.autoresizingMask = [.width, .height]
            glass.contentView = chrome
            return glass
        }
        let effect = NSVisualEffectView(frame: chrome.bounds)
        effect.material = dark ? .hudWindow : .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = radius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        let tint = NSView(frame: effect.bounds)
        tint.wantsLayer = true
        tint.layer?.backgroundColor = skinFill(dark: dark).withAlphaComponent(0.18).cgColor
        tint.autoresizingMask = [.width, .height]
        chrome.frame = effect.bounds
        chrome.autoresizingMask = [.width, .height]
        effect.addSubview(tint)
        effect.addSubview(chrome)
        return effect
    }

    static func makeBar(frame: NSRect, radius: CGFloat, dark: Bool) -> NSView {
        makeBarBody(frame: frame, radius: radius, dark: dark)
    }

    /// Dark plate behind Tile hover type. White title needs this on bright art.
    static let hoverFill = NSColor(srgbRed: 28 / 255, green: 26 / 255, blue: 24 / 255, alpha: 0.82)

    private static func opaqueHost(chrome: NSView, radius: CGFloat, dark: Bool) -> NSView {
        let host = NSView(frame: chrome.bounds)
        host.wantsLayer = true
        host.layer?.backgroundColor = skinFill(dark: dark).cgColor
        host.layer?.cornerRadius = radius
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        chrome.frame = host.bounds
        chrome.autoresizingMask = [.width, .height]
        host.addSubview(chrome)
        return host
    }

    private static func makeBarBody(frame: NSRect, radius: CGFloat, dark: Bool) -> NSView {
        if snapshotCapture || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            let bar = NSView(frame: frame)
            bar.wantsLayer = true
            bar.layer?.backgroundColor = hoverFill.cgColor
            bar.layer?.cornerRadius = radius
            bar.layer?.cornerCurve = .continuous
            bar.layer?.masksToBounds = true
            return bar
        }
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.cornerRadius = radius
            glass.tintColor = hoverFill
            return glass
        }
        let effect = NSVisualEffectView(frame: frame)
        effect.material = .hudWindow
        effect.blendingMode = .withinWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = radius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        let tint = NSView(frame: effect.bounds)
        tint.wantsLayer = true
        tint.layer?.backgroundColor = hoverFill.cgColor
        tint.autoresizingMask = [.width, .height]
        effect.addSubview(tint)
        return effect
    }

    static func skinFill(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 56 / 255, green: 52 / 255, blue: 49 / 255, alpha: 1)
            : NSColor(srgbRed: 235 / 255, green: 225 / 255, blue: 217 / 255, alpha: 1)
    }
}

/// Glass bars must not steal Mini clicks.
final class MiniGlassPassthrough: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
