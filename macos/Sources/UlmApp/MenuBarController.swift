import AppKit
import UlmCore

/// Snapshot of playback the status item needs to draw itself and its menu.
struct MenuBarNowPlaying: Equatable {
    var title: String
    var artist: String
    var sourceLabel: String
    var hasTrack: Bool
    var playing: Bool
    var paused: Bool
    var liked: Bool
    var playEnabled: Bool
    var nextEnabled: Bool
    var previousEnabled: Bool
    var likeEnabled: Bool
    var likeTooltip: String?
}

/// Optional menu-bar extra with the current song, transport, and window commands.
final class MenuBarController: NSObject, NSMenuDelegate {
    /// Reserved width of the song text. Matches `menuBarTitleMaxWidthPoints`.
    static let titleMaxWidth: CGFloat = CGFloat(menuBarTitleMaxWidthPoints)
    /// Icon slot plus a hair of padding before the title.
    static let iconSlotWidth: CGFloat = 22
    static let titleLeadingGap: CGFloat = 4
    /// Fixed length while a title is visible, so track changes do not reflow the menu bar.
    static var titledItemLength: CGFloat { iconSlotWidth + titleLeadingGap + titleMaxWidth }

    private var item: NSStatusItem?
    private var nowPlaying = MenuBarNowPlaying(
        title: "",
        artist: "",
        sourceLabel: "Local",
        hasTrack: false,
        playing: false,
        paused: false,
        liked: false,
        playEnabled: true,
        nextEnabled: true,
        previousEnabled: true,
        likeEnabled: false,
        likeTooltip: companionLikeUnavailableTooltip
    )
    private var showTitle = false
    private var titleStyle: MenuBarTitleStyle = .title
    private var menuIsOpen = false

    var onPlayPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onLike: (() -> Void)?
    var onShowUlm: (() -> Void)?
    var onSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    func setEnabled(_ enabled: Bool) {
        if enabled {
            install()
        } else {
            remove()
        }
    }

    func sync(
        nowPlaying: MenuBarNowPlaying,
        showTitle: Bool,
        style: MenuBarTitleStyle
    ) {
        let titleChanged = self.showTitle != showTitle || self.titleStyle != style
        let playbackChanged = self.nowPlaying != nowPlaying
        guard titleChanged || playbackChanged else { return }
        self.nowPlaying = nowPlaying
        self.showTitle = showTitle
        self.titleStyle = style
        applyButton()
        if !menuIsOpen {
            rebuildMenu()
        }
    }

    private func install() {
        if item != nil { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.templateIcon()
        item.button?.image?.isTemplate = true
        item.button?.imagePosition = .imageOnly
        item.button?.font = NSFont.menuBarFont(ofSize: 0)
        self.item = item
        applyButton()
        rebuildMenu()
    }

    private func remove() {
        if let item {
            NSStatusBar.system.removeStatusItem(item)
        }
        item = nil
    }

    private func applyButton() {
        guard let item, let button = item.button else { return }
        button.image = Self.templateIcon()
        button.image?.isTemplate = true
        button.font = NSFont.menuBarFont(ofSize: 0)
        button.lineBreakMode = .byTruncatingTail
        button.imageHugsTitle = true

        let text = visibleTitle()
        if text.isEmpty {
            button.imagePosition = .imageOnly
            button.title = ""
            button.attributedTitle = NSAttributedString(string: "")
            item.length = NSStatusItem.squareLength
            button.toolTip = "Ulm"
        } else {
            button.imagePosition = .imageLeading
            let color: NSColor = nowPlaying.paused ? .secondaryLabelColor : .labelColor
            button.attributedTitle = NSAttributedString(
                string: text,
                attributes: [
                    .font: NSFont.menuBarFont(ofSize: 0),
                    .foregroundColor: color,
                ]
            )
            item.length = Self.titledItemLength
            button.toolTip = menuBarNowPlayingLine(
                title: nowPlaying.title,
                artist: nowPlaying.artist,
                source: nowPlaying.sourceLabel
            )
        }
    }

    private func visibleTitle() -> String {
        guard showTitle else { return "" }
        return menuBarDisplayTitle(
            hasCurrentTrack: nowPlaying.hasTrack,
            title: nowPlaying.title,
            artist: nowPlaying.artist,
            style: titleStyle,
            maxWidth: menuBarTitleMaxWidthPoints,
            measure: Self.measureTitle
        )
    }

    static func measureTitle(_ text: String) -> Double {
        let font = NSFont.menuBarFont(ofSize: 0)
        let size = (text as NSString).size(withAttributes: [.font: font])
        return Double(size.width)
    }

    func rebuildMenu() {
        item?.menu = makeMenu()
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        let headerTitle: String
        if nowPlaying.hasTrack {
            headerTitle = menuBarNowPlayingLine(
                title: nowPlaying.title,
                artist: nowPlaying.artist,
                source: nowPlaying.sourceLabel
            )
        } else {
            headerTitle = "Nothing playing"
        }
        let header = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(NSMenuItem.separator())

        let playTitle = nowPlaying.playing ? "Pause" : "Play"
        menu.addItem(Self.command(playTitle, action: #selector(playPause), enabled: nowPlaying.playEnabled, target: self))
        menu.addItem(Self.command("Next", action: #selector(next), enabled: nowPlaying.nextEnabled, target: self))
        menu.addItem(Self.command("Previous", action: #selector(previous), enabled: nowPlaying.previousEnabled, target: self))
        let likeTitle = nowPlaying.liked ? "Unlike" : "Like"
        let like = Self.command(likeTitle, action: #selector(like), enabled: nowPlaying.likeEnabled, target: self)
        like.toolTip = nowPlaying.likeEnabled ? nil : (nowPlaying.likeTooltip ?? companionLikeUnavailableTooltip)
        menu.addItem(like)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(Self.command("Show Ulm", action: #selector(showUlm), enabled: true, target: self))
        menu.addItem(Self.command("Settings…", action: #selector(openSettings), enabled: true, target: self, keyEquivalent: ","))
        menu.addItem(Self.command("Quit Ulm", action: #selector(quit), enabled: true, target: self, keyEquivalent: "q"))
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        menuNeedsUpdate(menu)
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        rebuildMenu()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let fresh = makeMenu()
        menu.removeAllItems()
        for item in fresh.items {
            fresh.removeItem(item)
            menu.addItem(item)
        }
        menu.autoenablesItems = false
    }

    private static func command(
        _ title: String,
        action: Selector,
        enabled: Bool,
        target: AnyObject,
        keyEquivalent: String = ""
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        item.isEnabled = enabled
        return item
    }

    @objc private func playPause() { onPlayPause?() }
    @objc private func next() { onNext?() }
    @objc private func previous() { onPrevious?() }
    @objc private func like() { onLike?() }
    @objc private func showUlm() { onShowUlm?() }
    @objc private func openSettings() { onSettings?() }
    @objc private func quit() { onQuit?() }

    /// Menu-bar Ulm mark: a circle outline and a 3×2 grille. Template, no colour.
    /// Drawn as 18 px and 36 px bitmaps so the ring and dots stay crisp at 1× and 2×.
    static func templateIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.addRepresentation(templateBitmap(scale: 1))
        image.addRepresentation(templateBitmap(scale: 2))
        image.isTemplate = true
        return image
    }

    private static func templateBitmap(scale: Int) -> NSBitmapImageRep {
        let side = 18 * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: side * 4,
            bitsPerPixel: 32
        )!
        rep.size = NSSize(width: 18, height: 18)
        guard let data = rep.bitmapData else { return rep }
        data.initialize(repeating: 0, count: side * side * 4)

        let cx = Double(side) / 2
        let cy = Double(side) / 2
        let outer = Double(side) / 2 - Double(scale)
        let stroke = 1.25 * Double(scale)
        let inner = outer - stroke

        for y in 0..<side {
            for x in 0..<side {
                let dx = Double(x) + 0.5 - cx
                let dy = Double(y) + 0.5 - cy
                let radius = (dx * dx + dy * dy).squareRoot()
                let onRing = radius <= outer && radius >= inner
                setPixel(data, side: side, x: x, y: y, on: onRing)
            }
        }

        // 3×2 grille, matching the small extension cut. Dots are whole pixels.
        let dot = 2 * scale
        let gap = 2 * scale
        let cols = 3
        let rows = 2
        let grilleW = cols * dot + (cols - 1) * gap
        let grilleH = rows * dot + (rows - 1) * gap
        let originX = (side - grilleW) / 2
        let originY = (side - grilleH) / 2
        for row in 0..<rows {
            for col in 0..<cols {
                let x0 = originX + col * (dot + gap)
                let y0 = originY + row * (dot + gap)
                for y in y0..<(y0 + dot) {
                    for x in x0..<(x0 + dot) {
                        setPixel(data, side: side, x: x, y: y, on: true)
                    }
                }
            }
        }
        return rep
    }

    private static func setPixel(_ data: UnsafeMutablePointer<UInt8>, side: Int, x: Int, y: Int, on: Bool) {
        guard on, x >= 0, y >= 0, x < side, y < side else { return }
        let offset = (y * side + x) * 4
        data[offset] = 0
        data[offset + 1] = 0
        data[offset + 2] = 0
        data[offset + 3] = 255
    }
}
