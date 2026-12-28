import AppKit

/// Optional menu-bar extra with transport and window commands.
final class MenuBarController: NSObject {
    private var item: NSStatusItem?
    var onPlayPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onToggleVisible: (() -> Void)?
    var onAlwaysOnTop: (() -> Void)?
    var onSettings: (() -> Void)?
    var alwaysOnTop = false

    func setEnabled(_ enabled: Bool) {
        if enabled {
            install()
        } else {
            remove()
        }
    }

    private func install() {
        if item != nil { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.templateIcon()
        item.button?.image?.isTemplate = true
        item.button?.target = self
        item.button?.action = #selector(toggleVisible)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.menu = nil
        self.item = item
        rebuildMenu()
    }

    private func remove() {
        if let item {
            NSStatusBar.system.removeStatusItem(item)
        }
        item = nil
    }

    func rebuildMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Play / Pause", action: #selector(playPause), keyEquivalent: "")
        menu.addItem(withTitle: "Next", action: #selector(next), keyEquivalent: "")
        menu.addItem(withTitle: "Previous", action: #selector(previous), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        let always = NSMenuItem(title: "Always on Top", action: #selector(toggleAlwaysOnTop), keyEquivalent: "")
        always.state = alwaysOnTop ? .on : .off
        menu.addItem(always)
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.items.forEach { $0.target = self }
        item?.menu = menu
    }

    @objc private func toggleVisible() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            item?.menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: item?.button?.bounds.height ?? 0), in: item?.button)
            return
        }
        onToggleVisible?()
    }

    @objc private func playPause() { onPlayPause?() }
    @objc private func next() { onNext?() }
    @objc private func previous() { onPrevious?() }
    @objc private func toggleAlwaysOnTop() { onAlwaysOnTop?() }
    @objc private func openSettings() { onSettings?() }

    /// Monochrome Ulm mark: a short grille and a play triangle.
    static func templateIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 2.5), xRadius: 2, yRadius: 2).stroke()
            NSColor.black.setStroke()
            let frame = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 2.5), xRadius: 2, yRadius: 2)
            frame.lineWidth = 1
            frame.stroke()
            for row in 0..<3 {
                for col in 0..<3 {
                    let x = 4.0 + CGFloat(col) * 2.2
                    let y = 11.2 - CGFloat(row) * 2.2
                    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 1.1, height: 1.1)).fill()
                }
            }
            let play = NSBezierPath()
            play.move(to: NSPoint(x: 11.2, y: 6.2))
            play.line(to: NSPoint(x: 14.6, y: 9.0))
            play.line(to: NSPoint(x: 11.2, y: 11.8))
            play.close()
            play.fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
