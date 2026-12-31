import AppKit
import UlmCore

/// Now-playing header for the status-item menu. Two lines, optional art,
/// and a marquee that runs only while the menu is open.
final class MenuBarHeaderView: NSView {
    static let artSide: CGFloat = 32
    static let artRadius: CGFloat = 4
    static let horizontalInset: CGFloat = 14
    static let verticalInset: CGFloat = 8
    static let lineGap: CGFloat = 2
    static let artGap: CGFloat = 8

    private let artView = NSImageView()
    private let titleLine = MenuBarMarqueeLine(
        font: NSFont.systemFont(ofSize: 13, weight: .semibold),
        color: .labelColor
    )
    private let subtitleLine = MenuBarMarqueeLine(
        font: NSFont.systemFont(ofSize: 11, weight: .regular),
        color: .secondaryLabelColor
    )

    private var menuWidth: CGFloat = CGFloat(menuBarMenuMinWidthPoints)
    private var showsArt = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        artView.imageScaling = .scaleProportionallyUpOrDown
        artView.wantsLayer = true
        artView.layer?.cornerRadius = Self.artRadius
        artView.layer?.masksToBounds = true
        addSubview(artView)
        addSubview(titleLine)
        addSubview(subtitleLine)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isFlipped: Bool { true }

    func apply(
        title: String,
        subtitle: String,
        artwork: NSImage?,
        width: CGFloat,
        reduceMotion: Bool
    ) {
        menuWidth = width
        showsArt = artwork != nil
        artView.image = artwork
        artView.isHidden = !showsArt
        titleLine.setText(title, reduceMotion: reduceMotion)
        subtitleLine.setText(subtitle, reduceMotion: reduceMotion)
        subtitleLine.isHidden = subtitle.isEmpty
        let height = preferredHeight(subtitleEmpty: subtitle.isEmpty)
        frame = NSRect(x: 0, y: 0, width: width, height: height)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    func startMarquee() {
        titleLine.start()
        if !subtitleLine.isHidden {
            subtitleLine.start()
        }
    }

    func stopMarquee() {
        titleLine.stop()
        subtitleLine.stop()
    }

    override func layout() {
        super.layout()
        let textX: CGFloat
        if showsArt {
            let artY = (bounds.height - Self.artSide) / 2
            artView.frame = NSRect(x: Self.horizontalInset, y: artY, width: Self.artSide, height: Self.artSide)
            textX = Self.horizontalInset + Self.artSide + Self.artGap
        } else {
            artView.frame = .zero
            textX = Self.horizontalInset
        }
        let textWidth = max(bounds.width - textX - Self.horizontalInset, 0)
        if subtitleLine.isHidden {
            let titleHeight: CGFloat = 18
            titleLine.frame = NSRect(
                x: textX,
                y: (bounds.height - titleHeight) / 2,
                width: textWidth,
                height: titleHeight
            )
            subtitleLine.frame = .zero
        } else {
            titleLine.frame = NSRect(x: textX, y: Self.verticalInset, width: textWidth, height: 18)
            subtitleLine.frame = NSRect(
                x: textX,
                y: Self.verticalInset + 18 + Self.lineGap,
                width: textWidth,
                height: 15
            )
        }
        titleLine.relayout()
        subtitleLine.relayout()
    }

    private func preferredHeight(subtitleEmpty: Bool) -> CGFloat {
        if showsArt {
            return max(Self.artSide + Self.verticalInset * 2, subtitleEmpty ? 40 : 52)
        }
        return subtitleEmpty ? 32 : 48
    }
}

/// One header line. Scrolls only when the text overflows and Reduce Motion is off.
final class MenuBarMarqueeLine: NSView {
    private let label = NSTextField(labelWithString: "")
    private let fadeOverlay = MenuBarFadeOverlay()
    private let font: NSFont
    private let color: NSColor
    private var fullText = ""
    private var reduceMotion = false
    private var timer: Timer?
    private var phase: Phase = .idle
    private var phaseStarted = Date()
    private var offset: CGFloat = 0

    private enum Phase {
        case idle
        case waiting
        case scrolling
        case ending
    }

    init(font: NSFont, color: NSColor) {
        self.font = font
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        label.font = font
        label.textColor = color
        label.drawsBackground = false
        label.isBezeled = false
        label.isEditable = false
        label.lineBreakMode = .byClipping
        label.isHidden = true
        addSubview(label)
        fadeOverlay.isHidden = true
        addSubview(fadeOverlay)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isFlipped: Bool { true }

    func setText(_ text: String, reduceMotion: Bool) {
        fullText = text
        self.reduceMotion = reduceMotion
        label.stringValue = text
        label.textColor = color
        label.toolTip = text
        label.setAccessibilityLabel(text)
        toolTip = text
        setAccessibilityLabel(text)
        offset = 0
        phase = .idle
        applyClipMode()
        relayout()
    }

    func start() {
        stop()
        guard menuBarShouldMarquee(
            reduceMotion: reduceMotion,
            textWidth: textWidth,
            availableWidth: Double(bounds.width)
        ) else { return }
        phase = .waiting
        phaseStarted = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        phase = .idle
        offset = 0
        relayout()
    }

    func relayout() {
        applyClipMode()
        let shouldScroll = menuBarShouldMarquee(
            reduceMotion: reduceMotion,
            textWidth: Double(textWidth),
            availableWidth: Double(bounds.width)
        )
        if shouldScroll {
            let width = max(textWidth, bounds.width)
            label.frame = NSRect(x: -offset, y: 0, width: width, height: bounds.height)
        } else {
            // Keep the field inside the line so truncatingTail can draw an ellipsis.
            label.frame = bounds
        }
        updateFadeMask()
        fadeOverlay.frame = bounds
        fadeOverlay.fadeLeft = offset > 0.5 && overflowing
        fadeOverlay.fadeRight = overflowing && offset < textWidth - bounds.width - 0.5
        fadeOverlay.isHidden = !overflowing
        fadeOverlay.needsDisplay = true
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = (reduceMotion || !overflowing) ? .byTruncatingTail : .byClipping
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        let drawRect: NSRect
        if overflowing {
            drawRect = NSRect(x: -offset, y: 0, width: max(textWidth, bounds.width), height: bounds.height)
        } else {
            drawRect = bounds
        }
        (fullText as NSString).draw(in: drawRect, withAttributes: attrs)
    }

    private var overflowing: Bool {
        menuBarShouldMarquee(
            reduceMotion: reduceMotion,
            textWidth: Double(textWidth),
            availableWidth: Double(bounds.width)
        )
    }

    private var textWidth: CGFloat {
        ceil((fullText as NSString).size(withAttributes: [.font: font]).width)
    }

    private func applyClipMode() {
        let overflow = menuBarShouldMarquee(
            reduceMotion: false,
            textWidth: Double(textWidth),
            availableWidth: Double(bounds.width)
        )
        if reduceMotion || !overflow {
            label.lineBreakMode = .byTruncatingTail
            label.frame = bounds
        } else {
            label.lineBreakMode = .byClipping
        }
    }

    private func tick() {
        let overflow = textWidth - bounds.width
        guard overflow > 0 else {
            stop()
            return
        }
        let elapsed = Date().timeIntervalSince(phaseStarted)
        switch phase {
        case .idle:
            break
        case .waiting:
            if elapsed >= menuBarMarqueeDelaySeconds {
                phase = .scrolling
                phaseStarted = Date()
            }
        case .scrolling:
            offset = min(CGFloat(elapsed * menuBarMarqueePointsPerSecond), overflow)
            relayout()
            if offset >= overflow - 0.5 {
                phase = .ending
                phaseStarted = Date()
            }
        case .ending:
            if elapsed >= menuBarMarqueeEndPauseSeconds {
                offset = 0
                phase = .waiting
                phaseStarted = Date()
                relayout()
            }
        }
    }

    private func updateFadeMask() {
        guard let layer else { return }
        let overflow = menuBarShouldMarquee(
            reduceMotion: reduceMotion,
            textWidth: Double(textWidth),
            availableWidth: Double(bounds.width)
        )
        guard overflow, bounds.width > 8 else {
            layer.mask = nil
            return
        }
        let fade = min(CGFloat(menuBarMarqueeFadePoints) / bounds.width, 0.22)
        let fadeLeft = offset > 0.5
        let fadeRight = offset < textWidth - bounds.width - 0.5
        let mask = CAGradientLayer()
        mask.frame = bounds
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        if fadeLeft && fadeRight {
            mask.colors = [
                NSColor.clear.cgColor,
                NSColor.black.cgColor,
                NSColor.black.cgColor,
                NSColor.clear.cgColor,
            ]
            mask.locations = [0, NSNumber(value: fade), NSNumber(value: 1 - fade), 1]
        } else if fadeLeft {
            mask.colors = [
                NSColor.clear.cgColor,
                NSColor.black.cgColor,
                NSColor.black.cgColor,
            ]
            mask.locations = [0, NSNumber(value: fade), 1]
        } else {
            mask.colors = [
                NSColor.black.cgColor,
                NSColor.black.cgColor,
                NSColor.clear.cgColor,
            ]
            mask.locations = [0, NSNumber(value: 1 - fade), 1]
        }
        layer.mask = mask
    }
}

/// Draws a soft destination-out fade on the clipped edge of a marquee line.
final class MenuBarFadeOverlay: NSView {
    var fadeLeft = false
    var fadeRight = false

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let fade = min(CGFloat(menuBarMarqueeFadePoints), bounds.width / 3)
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        if fadeLeft {
            drawFade(in: NSRect(x: 0, y: 0, width: fade, height: bounds.height), fromOpaqueAtStart: true)
        }
        if fadeRight {
            drawFade(
                in: NSRect(x: bounds.width - fade, y: 0, width: fade, height: bounds.height),
                fromOpaqueAtStart: false
            )
        }
        ctx.restoreGState()
    }

    private func drawFade(in rect: NSRect, fromOpaqueAtStart: Bool) {
        let colors = fromOpaqueAtStart
            ? [NSColor.black.cgColor, NSColor.clear.cgColor]
            : [NSColor.clear.cgColor, NSColor.black.cgColor]
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors as CFArray,
            locations: [0, 1]
        ) else { return }
        let start = CGPoint(x: rect.minX, y: rect.midY)
        let end = CGPoint(x: rect.maxX, y: rect.midY)
        NSGraphicsContext.current?.cgContext.drawLinearGradient(
            gradient,
            start: start,
            end: end,
            options: []
        )
    }
}
