import AppKit
import UlmCore

/// System glass for Mini. Falls back to visual effect, then to the opaque skin.
enum MiniGlass {
    static func makeHost(chrome: NSView, size: MiniSize, dark: Bool) -> NSView {
        let radius = CGFloat(miniCornerRadius(size: size))
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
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
        let bar = makeBarBody(frame: frame, radius: radius, dark: dark)
        return bar
    }

    private static func makeBarBody(frame: NSRect, radius: CGFloat, dark: Bool) -> NSView {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            let bar = NSView(frame: frame)
            bar.wantsLayer = true
            bar.layer?.backgroundColor = skinFill(dark: dark).cgColor
            bar.layer?.cornerRadius = radius
            bar.layer?.cornerCurve = .continuous
            bar.layer?.masksToBounds = true
            return bar
        }
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.cornerRadius = radius
            glass.tintColor = skinFill(dark: dark).withAlphaComponent(dark ? 0.28 : 0.22)
            return glass
        }
        let effect = NSVisualEffectView(frame: frame)
        effect.material = dark ? .hudWindow : .popover
        effect.blendingMode = .withinWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = radius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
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
