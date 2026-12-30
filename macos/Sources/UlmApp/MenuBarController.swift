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

    /// Monochrome Ulm mark: a top-right dot and a small speaker grille.
    static func templateIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let frame = NSBezierPath(
                roundedRect: rect.insetBy(dx: 1.5, dy: 1.5),
                xRadius: 3.4,
                yRadius: 3.4
            )
            frame.lineWidth = 1
            frame.stroke()
            NSBezierPath(ovalIn: NSRect(x: 11.7, y: 11.6, width: 2.8, height: 2.8)).fill()
            for row in 0..<3 {
                for col in 0..<4 {
                    let x = 3.7 + CGFloat(col) * 2.35
                    let y = 3.8 + CGFloat(row) * 2.15
                    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 1.25, height: 1.25)).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
