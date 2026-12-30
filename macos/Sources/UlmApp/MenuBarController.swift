import AppKit
import UlmCore

/// Snapshot of playback the status item needs to draw itself and its menu.
struct MenuBarNowPlaying: Equatable {
    var title: String
    var artist: String
    var sourceLabel: String
    var album: String
    var artworkPath: String?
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
        album: "",
        artworkPath: nil,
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
    private var headerView: MenuBarHeaderView?
    private var openMenu: NSMenu?
    /// Screenshot override. Nil follows the system Reduce Motion setting.
    var reduceMotionOverride: Bool?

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
        if menuIsOpen, let openMenu {
            refreshOpenMenu(openMenu)
        } else {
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
        populate(menu)
        return menu
    }

    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        let width = menuWidth()
        menu.minimumWidth = width
        let header = NSMenuItem()
        let view = MenuBarHeaderView(frame: NSRect(x: 0, y: 0, width: width, height: 48))
        headerView = view
        header.view = view
        header.isEnabled = true
        menu.addItem(header)
        applyHeader(width: width)
        menu.addItem(NSMenuItem.separator())

        let transportEnabled = nowPlaying.hasTrack
        menu.addItem(Self.command(
            "Previous",
            symbol: "backward.fill",
            action: #selector(previous),
            enabled: transportEnabled && nowPlaying.previousEnabled,
            target: self
        ))
        let playTitle = nowPlaying.playing ? "Pause" : "Play"
        let playSymbol = nowPlaying.playing ? "pause.fill" : "play.fill"
        menu.addItem(Self.command(
            playTitle,
            symbol: playSymbol,
            action: #selector(playPause),
            enabled: transportEnabled && nowPlaying.playEnabled,
            target: self,
            keyEquivalent: " "
        ))
        menu.addItem(Self.command(
            "Next",
            symbol: "forward.fill",
            action: #selector(next),
            enabled: transportEnabled && nowPlaying.nextEnabled,
            target: self
        ))
        let likeTitle = nowPlaying.liked ? "Unlike" : "Like"
        let like = Self.command(
            likeTitle,
            symbol: nowPlaying.liked ? "heart.fill" : "heart",
            action: #selector(like),
            enabled: transportEnabled && nowPlaying.likeEnabled,
            target: self,
            tint: nowPlaying.liked ? Self.likedHeartColor : nil
        )
        like.toolTip = nowPlaying.likeEnabled ? nil : (nowPlaying.likeTooltip ?? companionLikeUnavailableTooltip)
        menu.addItem(like)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(Self.command("Show Ulm", symbol: "macwindow", action: #selector(showUlm), enabled: true, target: self))
        menu.addItem(Self.command(
            "Settings…",
            symbol: "gearshape",
            action: #selector(openSettings),
            enabled: true,
            target: self,
            keyEquivalent: ","
        ))
        menu.addItem(Self.command(
            "Quit Ulm",
            symbol: "power",
            action: #selector(quit),
            enabled: true,
            target: self,
            keyEquivalent: "q"
        ))
    }

    private func refreshOpenMenu(_ menu: NSMenu) {
        populate(menu)
        headerView?.startMarquee()
    }

    private func menuWidth() -> CGFloat {
        let title = menuBarHeaderTitle(hasTrack: nowPlaying.hasTrack, title: nowPlaying.title)
        let album = resolvedAlbum()
        let subtitle = menuBarHeaderSubtitle(
            hasTrack: nowPlaying.hasTrack,
            artist: nowPlaying.artist,
            album: album,
            source: nowPlaying.sourceLabel,
            includeAlbum: true
        )
        let titleWidth = (title as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
        ]).width
        let subtitleWidth = (subtitle as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 11),
        ]).width
        let art: CGFloat = MenuBarArtwork.image(for: nowPlaying.artworkPath) == nil
            ? 0
            : MenuBarHeaderView.artSide + MenuBarHeaderView.artGap
        let content = Double(max(titleWidth, subtitleWidth) + art + MenuBarHeaderView.horizontalInset * 2)
        return CGFloat(menuBarMenuWidth(contentWidth: content))
    }

    private func resolvedAlbum() -> String {
        let companionAlbum = nowPlaying.album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !companionAlbum.isEmpty { return companionAlbum }
        return MenuBarArtwork.album(for: nowPlaying.artworkPath)
    }

    private func applyHeader(width: CGFloat) {
        let artwork = MenuBarArtwork.image(for: nowPlaying.artworkPath)
        let album = resolvedAlbum()
        let textWidth = width - MenuBarHeaderView.horizontalInset * 2
            - (artwork == nil ? 0 : MenuBarHeaderView.artSide + MenuBarHeaderView.artGap)
        let albumLine = menuBarHeaderSubtitle(
            hasTrack: nowPlaying.hasTrack,
            artist: nowPlaying.artist,
            album: album,
            source: nowPlaying.sourceLabel,
            includeAlbum: true
        )
        let albumWidth = (albumLine as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 11),
        ]).width
        let includeAlbum = !album.isEmpty && albumWidth <= textWidth
        let subtitle = menuBarHeaderSubtitle(
            hasTrack: nowPlaying.hasTrack,
            artist: nowPlaying.artist,
            album: album,
            source: nowPlaying.sourceLabel,
            includeAlbum: includeAlbum
        )
        headerView?.apply(
            title: menuBarHeaderTitle(hasTrack: nowPlaying.hasTrack, title: nowPlaying.title),
            subtitle: subtitle,
            artwork: artwork,
            width: width,
            reduceMotion: reduceMotionEnabled
        )
    }

    private var reduceMotionEnabled: Bool {
        if let reduceMotionOverride { return reduceMotionOverride }
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private static let likedHeartColor = NSColor(
        srgbRed: 0xE4 / 255,
        green: 0x3C / 255,
        blue: 0x19 / 255,
        alpha: 1
    )

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        openMenu = menu
        menuNeedsUpdate(menu)
        headerView?.startMarquee()
    }

    func menuDidClose(_ menu: NSMenu) {
        headerView?.stopMarquee()
        menuIsOpen = false
        openMenu = nil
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
        symbol: String,
        action: Selector,
        enabled: Bool,
        target: AnyObject,
        keyEquivalent: String = "",
        tint: NSColor? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        item.isEnabled = enabled
        item.image = symbolImage(symbol, tint: tint)
        return item
    }

    private static func symbolImage(_ name: String, tint: NSColor?) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        guard var image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        if let tint {
            image = image.tinted(tint)
            image.isTemplate = false
        } else {
            image.isTemplate = true
        }
        image.size = NSSize(width: 16, height: 16)
        return image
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

private extension NSImage {
    func tinted(_ color: NSColor) -> NSImage {
        let copy = NSImage(size: size)
        copy.lockFocus()
        color.set()
        let rect = NSRect(origin: .zero, size: size)
        draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        rect.fill(using: .sourceAtop)
        copy.unlockFocus()
        return copy
    }
}
