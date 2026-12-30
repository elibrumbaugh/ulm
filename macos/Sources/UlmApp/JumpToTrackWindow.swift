import AppKit
import UlmCore

/// Compact keyboard-first Jump-to-Track panel.
final class JumpToTrackController: NSWindowController, NSTextFieldDelegate {
    unowned let player: PlayerController
    private let chrome: JumpToTrackView
    private var hits: [JumpHit] = []
    private var selected = 0
    private var searchWork: DispatchWorkItem?

    init(player: PlayerController) {
        self.player = player
        chrome = JumpToTrackView(player: player)
        let panel = CompactPanel(
            contentRect: NSRect(x: 0, y: 0, width: 275, height: 168),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = player.alwaysOnTop ? .floating : .modalPanel
        panel.contentView = chrome
        super.init(window: panel)
        chrome.field.delegate = self
        chrome.onCancel = { [weak self] in self?.closeJump() }
        chrome.onMove = { [weak self] delta in self?.move(delta) }
        chrome.onConfirm = { [weak self] queue in self?.confirm(queue: queue) }
        chrome.onQueueClick = { [weak self] in self?.confirm(queue: true) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func toggle(relativeTo anchor: NSWindow?) {
        if window?.isVisible == true {
            closeJump()
        } else {
            showJump(relativeTo: anchor)
        }
    }

    func showJump(relativeTo anchor: NSWindow?) {
        refreshHits(query: "")
        chrome.field.stringValue = ""
        chrome.hits = hits
        chrome.selected = 0
        chrome.spotifyMode = player.jumpUsesSpotify
        chrome.applyFieldChrome()
        chrome.needsDisplay = true
        if let anchor {
            var frame = window?.frame ?? .zero
            frame.origin = NSPoint(
                x: anchor.frame.minX,
                y: anchor.frame.minY - frame.height - 8
            )
            window?.setFrame(frame, display: true)
        }
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(chrome.field)
        chrome.applyFieldChrome()
        NSApp.activate(ignoringOtherApps: true)
    }

    func closeJump() {
        window?.orderOut(nil)
        onClose?()
    }

    var onClose: (() -> Void)?

    func controlTextDidChange(_ obj: Notification) {
        let query = chrome.field.stringValue
        searchWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refreshHits(query: query)
        }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (player.jumpUsesSpotify ? 0.18 : 0), execute: work)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            move(1)
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            move(-1)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let queue = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            confirm(queue: queue)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            closeJump()
            return true
        }
        return false
    }

    private func refreshHits(query: String) {
        if player.jumpUsesSpotify {
            chrome.status = query.isEmpty ? "Search Spotify" : "Searching…"
            chrome.needsDisplay = true
            player.spotifySession.search(query: query) { [weak self] hits in
                guard let self else { return }
                self.hits = hits
                self.selected = 0
                self.chrome.hits = hits
                self.chrome.selected = 0
                self.chrome.status = hits.isEmpty ? (query.isEmpty ? "Search Spotify" : "No matches") : ""
                self.chrome.needsDisplay = true
            }
            return
        }
        let model = player.model
        hits = fuzzyFilterPlaylist(
            query: query,
            titles: model.rows.map(\.title),
            subtitles: model.rows.map(\.path)
        )
        selected = 0
        chrome.hits = hits
        chrome.selected = 0
        chrome.status = hits.isEmpty ? "No matches" : ""
        chrome.spotifyMode = false
        chrome.needsDisplay = true
    }

    private func move(_ delta: Int) {
        guard !hits.isEmpty else { return }
        selected = min(max(selected + delta, 0), hits.count - 1)
        chrome.selected = selected
        chrome.needsDisplay = true
    }

    private func confirm(queue: Bool) {
        guard hits.indices.contains(selected) else { return }
        let hit = hits[selected]
        if player.jumpUsesSpotify {
            if queue {
                player.spotifySession.enqueue(uri: hit.uri)
            } else {
                player.spotifySession.play(uri: hit.uri)
            }
        } else {
            player.selectedPlaylistIndex = hit.index
            _ = player.engine.playlistPlay(index: hit.index)
            player.refresh()
        }
        closeJump()
    }
}

final class JumpToTrackView: NSView, NSTextFieldDelegate {
    unowned let player: PlayerController
    let field = NSTextField(string: "")
    var hits: [JumpHit] = []
    var selected = 0
    var status = ""
    var spotifyMode = false
    var onCancel: (() -> Void)?
    var onMove: ((Int) -> Void)?
    var onConfirm: ((Bool) -> Void)?
    var onQueueClick: (() -> Void)?

    init(player: PlayerController) {
        self.player = player
        super.init(frame: NSRect(x: 0, y: 0, width: 275, height: 168))
        wantsLayer = true
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        field.placeholderString = "Jump to track"
        addSubview(field)
        applyFieldChrome()
    }

    func applyFieldChrome() {
        let ink = player.palette.ink
        field.textColor = ink
        field.backgroundColor = .clear
        if let editor = field.currentEditor() as? NSTextView {
            editor.textColor = ink
            editor.insertionPointColor = ink
            editor.backgroundColor = .clear
            editor.drawsBackground = false
        }
        let placeholder = NSAttributedString(
            string: "Jump to track",
            attributes: [
                .foregroundColor: player.palette.muted,
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            ]
        )
        field.placeholderAttributedString = placeholder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let scale = CGFloat(player.scale.factor)
        field.frame = NSRect(x: 12 * scale, y: 22 * scale, width: bounds.width - 24 * scale, height: 18 * scale)
        applyFieldChrome()
    }

    override func draw(_ dirtyRect: NSRect) {
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
        let snap = scaleNeedsBackingSnap(player.scale.factor)
        PixelSnap.with(backing: backing, enabled: snap) {
            drawJumpChrome()
        }
    }

    private func drawJumpChrome() {
        let p = player.palette
        let scale = CGFloat(player.scale.factor)
        fill(bounds, p.canvas)
        p.frame.setStroke()
        let hair = CGFloat(backingHairline(studio: true, windowScale: player.scale.factor, backingScale: Double(window?.backingScaleFactor ?? 1)))
        let border = NSBezierPath(rect: PixelSnap.align(bounds).insetBy(dx: hair / 2, dy: hair / 2))
        border.lineWidth = hair
        border.stroke()
        StudioType.draw(
            spotifyMode ? "SPOTIFY" : "JUMP",
            at: NSPoint(x: 10 * scale, y: 6 * scale),
            color: p.tertiary,
            size: 8 * scale,
            weight: .medium,
            tracking: 1.2 * scale
        )
        if spotifyMode {
            StudioType.drawRight(
                "+Q",
                right: bounds.width - 10 * scale,
                y: 6 * scale,
                color: p.muted,
                size: 8 * scale
            )
        }
        fill(
            NSRect(x: 8 * scale, y: 42 * scale, width: bounds.width - 16 * scale, height: 0.5 * scale),
            p.line
        )

        if hits.isEmpty {
            StudioType.draw(
                status.isEmpty ? "No matches" : status,
                at: NSPoint(x: 12 * scale, y: 52 * scale),
                color: p.muted,
                size: 11 * scale
            )
            return
        }
        let visible = min(hits.count, 6)
        for i in 0..<visible {
            let y = 48 * scale + CGFloat(i) * 18 * scale
            if i == selected {
                fill(NSRect(x: 8 * scale, y: y, width: bounds.width - 16 * scale, height: 16 * scale), p.playlistSelected)
                fill(NSRect(x: 8 * scale, y: y + 2 * scale, width: 2 * scale, height: 12 * scale), p.accent)
            }
            let title = StudioType.ellipsize(
                hits[i].displayTitle,
                maxWidth: bounds.width - 36 * scale,
                size: 11 * scale
            )
            StudioType.draw(
                title,
                at: NSPoint(x: 16 * scale, y: y + 2 * scale),
                color: i == selected ? p.ink : p.muted,
                size: 11 * scale
            )
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let scale = CGFloat(player.scale.factor)
        if spotifyMode, point.x > bounds.width - 36 * scale, point.y < 18 * scale {
            onQueueClick?()
            return
        }
        let index = Int((point.y - 48 * scale) / (18 * scale))
        if hits.indices.contains(index) {
            selected = index
            needsDisplay = true
            if event.clickCount >= 2 {
                onConfirm?(false)
            }
        }
    }
}
