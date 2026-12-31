import Foundation

/// Mini player layout. Tile is art-only; Deck stacks controls; Strip is horizontal.
public enum MiniLayout: String, Equatable, Sendable, CaseIterable {
    case tile
    case deck
    case strip

    public var menuTitle: String {
        switch self {
        case .tile: return "Tile"
        case .deck: return "Deck"
        case .strip: return "Strip"
        }
    }
}

/// Mini player size step.
public enum MiniSize: String, Equatable, Sendable, CaseIterable {
    case small
    case medium
    case large

    public var menuTitle: String {
        switch self {
        case .small: return "S"
        case .medium: return "M"
        case .large: return "L"
        }
    }

    public var next: MiniSize {
        switch self {
        case .small: return .medium
        case .medium: return .large
        case .large: return .small
        }
    }
}

/// Persisted Mini window state. Position is AppKit origin (bottom-left).
public struct MiniPlayerState: Equatable, Sendable {
    public var active: Bool
    public var layout: MiniLayout
    public var size: MiniSize
    public var originX: Double?
    public var originY: Double?
    public var alwaysOnTop: Bool
    public var allSpaces: Bool

    public init(
        active: Bool = false,
        layout: MiniLayout = .tile,
        size: MiniSize = .medium,
        originX: Double? = nil,
        originY: Double? = nil,
        alwaysOnTop: Bool = true,
        allSpaces: Bool = false
    ) {
        self.active = active
        self.layout = layout
        self.size = size
        self.originX = originX
        self.originY = originY
        self.alwaysOnTop = alwaysOnTop
        self.allSpaces = allSpaces
    }

    public static let `default` = MiniPlayerState()
}

/// UserDefaults keys for Mini persistence.
public enum MiniDefaultsKey {
    public static let active = "ulm.mini.active"
    public static let layout = "ulm.mini.layout"
    public static let size = "ulm.mini.size"
    public static let originX = "ulm.mini.originX"
    public static let originY = "ulm.mini.originY"
    public static let alwaysOnTop = "ulm.mini.alwaysOnTop"
    public static let allSpaces = "ulm.mini.allSpaces"
}

/// Painted Mini key and the larger hit target around it.
public struct MiniKeyMetrics: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public var hit: Double
    public var gap: Double
}

public func miniKeyMetrics(size: MiniSize) -> MiniKeyMetrics {
    switch size {
    case .small: return MiniKeyMetrics(width: 24, height: 20, hit: 24, gap: 4)
    case .medium: return MiniKeyMetrics(width: 32, height: 22, hit: 28, gap: 4)
    case .large: return MiniKeyMetrics(width: 40, height: 26, hit: 32, gap: 4)
    }
}

public func miniTitlePointSize(size: MiniSize) -> Double {
    switch size {
    case .small: return 11
    case .medium: return 13
    case .large: return 15
    }
}

public func miniSecondaryPointSize(size: MiniSize) -> Double {
    switch size {
    case .small: return 10
    case .medium: return 11
    case .large: return 13
    }
}

/// Logical Mini window size in points at 1×. Independent of tower scale.
public func miniWindowSize(layout: MiniLayout, size: MiniSize) -> (width: Double, height: Double) {
    switch (layout, size) {
    case (.tile, .small): return (128, 128)
    case (.tile, .medium): return (168, 168)
    case (.tile, .large): return (248, 248)
    case (.deck, .small): return (128, 207)
    case (.deck, .medium): return (168, 265)
    case (.deck, .large): return (240, 341)
    case (.strip, .small): return (336, 52)
    case (.strip, .medium): return (416, 64)
    case (.strip, .large): return (512, 80)
    }
}

/// Art well inside a Mini layout.
public func miniArtRect(layout: MiniLayout, size: MiniSize) -> LogicalRect {
    let window = miniWindowSize(layout: layout, size: size)
    switch layout {
    case .tile:
        return LogicalRect(x: 0, y: 0, width: window.width, height: window.height)
    case .deck:
        return LogicalRect(x: 0, y: 0, width: window.width, height: window.width)
    case .strip:
        return LogicalRect(x: 0, y: 0, width: window.height, height: window.height)
    }
}

/// Pixel side needed for album art at a given backing scale.
public func miniArtPixelSide(layout: MiniLayout, size: MiniSize, backingScale: Double) -> Int {
    let art = miniArtRect(layout: layout, size: size)
    let side = max(art.width, art.height) * max(backingScale, 1)
    return max(Int(side.rounded(.up)), 1)
}

/// Apply a layout change. Size is preserved.
public func miniApplyingLayout(_ state: MiniPlayerState, layout: MiniLayout) -> MiniPlayerState {
    var next = state
    next.layout = layout
    return next
}

/// Apply a size change. Layout is preserved.
public func miniApplyingSize(_ state: MiniPlayerState, size: MiniSize) -> MiniPlayerState {
    var next = state
    next.size = size
    return next
}

/// Enter Mini. Always on Top defaults to on the first time Mini is used.
public func miniEntering(_ state: MiniPlayerState, firstUse: Bool) -> MiniPlayerState {
    var next = state
    next.active = true
    if firstUse {
        next.alwaysOnTop = true
    }
    return next
}

/// Leave Mini and restore the tower. Layout, size, and position stay stored.
public func miniLeaving(_ state: MiniPlayerState) -> MiniPlayerState {
    var next = state
    next.active = false
    return next
}

/// Encode Mini state into a defaults dictionary.
public func miniEncodeDefaults(_ state: MiniPlayerState) -> [String: Any] {
    var values: [String: Any] = [
        MiniDefaultsKey.active: state.active,
        MiniDefaultsKey.layout: state.layout.rawValue,
        MiniDefaultsKey.size: state.size.rawValue,
        MiniDefaultsKey.alwaysOnTop: state.alwaysOnTop,
        MiniDefaultsKey.allSpaces: state.allSpaces,
    ]
    if let originX = state.originX { values[MiniDefaultsKey.originX] = originX }
    if let originY = state.originY { values[MiniDefaultsKey.originY] = originY }
    return values
}

/// Decode Mini state from a defaults dictionary. Missing keys keep defaults.
public func miniDecodeDefaults(_ values: [String: Any]) -> MiniPlayerState {
    var state = MiniPlayerState.default
    if let active = values[MiniDefaultsKey.active] as? Bool {
        state.active = active
    }
    if let raw = values[MiniDefaultsKey.layout] as? String, let layout = MiniLayout(rawValue: raw) {
        state.layout = layout
    }
    if let raw = values[MiniDefaultsKey.size] as? String, let size = MiniSize(rawValue: raw) {
        state.size = size
    }
    if let x = miniDefaultsDouble(values[MiniDefaultsKey.originX]) {
        state.originX = x
    }
    if let y = miniDefaultsDouble(values[MiniDefaultsKey.originY]) {
        state.originY = y
    }
    if let always = values[MiniDefaultsKey.alwaysOnTop] as? Bool {
        state.alwaysOnTop = always
    } else if values[MiniDefaultsKey.alwaysOnTop] == nil {
        state.alwaysOnTop = true
    }
    if let spaces = values[MiniDefaultsKey.allSpaces] as? Bool {
        state.allSpaces = spaces
    }
    return state
}

/// True when Always on Top has never been stored, so Mini should default it on.
public func miniAlwaysOnTopIsUnset(_ values: [String: Any]) -> Bool {
    values[MiniDefaultsKey.alwaysOnTop] == nil
}

func miniDefaultsDouble(_ value: Any?) -> Double? {
    if let number = value as? Double { return number }
    if let number = value as? Int { return Double(number) }
    if let number = value as? NSNumber { return number.doubleValue }
    return nil
}

/// One Spotify album image candidate.
public struct SpotifyAlbumImage: Equatable, Sendable {
    public var url: String
    public var width: Int
    public var height: Int

    public init(url: String, width: Int, height: Int) {
        self.url = url
        self.width = width
        self.height = height
    }

    public var minSide: Int { min(width, height) }
}

/// Parse `item.album.images` from a Spotify player or track payload.
public func parseSpotifyAlbumImages(_ raw: Any?) -> [SpotifyAlbumImage] {
    guard let rows = raw as? [[String: Any]] else { return [] }
    return rows.compactMap { row in
        let url = (row["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !url.isEmpty else { return nil }
        return SpotifyAlbumImage(
            url: url,
            width: jsonInt(row["width"]) ?? 0,
            height: jsonInt(row["height"]) ?? 0
        )
    }
}

/// Pick the smallest Spotify image that still covers `neededSide`, else the largest.
public func spotifyPickAlbumImage(_ images: [SpotifyAlbumImage], neededSide: Int) -> SpotifyAlbumImage? {
    let usable = images.filter { !$0.url.isEmpty }
    guard !usable.isEmpty else { return nil }
    let covering = usable.filter { $0.minSide >= neededSide }.sorted { $0.minSide < $1.minSide }
    if let match = covering.first { return match }
    return usable.max { $0.minSide < $1.minSide }
}

/// Prefer a high-resolution YouTube / YouTube Music thumbnail.
public func ytmHighResThumbnail(_ raw: String, videoId: String = "") -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if let upgraded = ytmUpgradeThumbnailURL(trimmed), !upgraded.isEmpty {
        return upgraded
    }
    let id = videoId.trimmingCharacters(in: .whitespacesAndNewlines)
    if !id.isEmpty {
        return "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg"
    }
    return trimmed
}

/// Rewrite a YouTube thumbnail URL to its high-res variant when possible.
public func ytmUpgradeThumbnailURL(_ raw: String) -> String? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let id = ytmVideoID(fromThumbnail: trimmed) {
        return "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg"
    }
    if trimmed.contains("googleusercontent.com") || trimmed.contains("ggpht.com") {
        return ytmUpgradeGoogleImageURL(trimmed)
    }
    return trimmed
}

/// Extract a YouTube video id from a thumbnail URL.
public func ytmVideoID(fromThumbnail raw: String) -> String? {
    let markers = ["/vi/", "/vi_webp/"]
    for marker in markers {
        guard let range = raw.range(of: marker) else { continue }
        let rest = raw[range.upperBound...]
        let id = rest.split(separator: "/").first.map(String.init) ?? ""
        if id.count >= 8 { return id }
    }
    return nil
}

func ytmUpgradeGoogleImageURL(_ raw: String) -> String {
    var text = raw
    if let eq = text.range(of: "=", options: .backwards) {
        let prefix = String(text[..<eq.lowerBound])
        let suffix = String(text[eq.upperBound...])
        if suffix.contains("w") || suffix.contains("h") || suffix.contains("s") {
            text = prefix + "=w720-h720-l90-rj"
            return text
        }
    }
    if text.contains("=s") {
        return text
    }
    return text
}

/// Hover overlay duration for Tile controls. Zero when Reduce Motion is on.
public func miniHoverDuration(reduceMotion: Bool) -> Double {
    reduceMotion ? 0 : 0.18
}

/// Corner radius for a Mini window. About 7 pt at M, scaled for S and L.
public func miniCornerRadius(size: MiniSize) -> Double {
    switch size {
    case .small: return 6
    case .medium: return 7
    case .large: return 8
    }
}

/// Deck control-strip geometry in flipped Mini coordinates.
public struct MiniDeckLayout: Equatable, Sendable {
    public var strip: LogicalRect
    public var title: LogicalRect?
    public var artist: LogicalRect?
    public var time: LogicalRect?
    public var previous: LogicalRect
    public var play: LogicalRect
    public var next: LogicalRect
    public var expand: LogicalRect
    public var progress: LogicalRect
}

/// Lay out the Deck strip so title, keys, and progress share one leading edge.
public func miniDeckLayout(size: MiniSize) -> MiniDeckLayout {
    let window = miniWindowSize(layout: .deck, size: size)
    let art = window.width
    let strip = LogicalRect(x: 0, y: art + 1, width: window.width, height: window.height - art - 1)
    let pad: Double = 8
    let keys = miniKeyMetrics(size: size)
    let titleH: Double = size == .large ? 18 : (size == .medium ? 16 : 14)
    let artistH: Double = size == .large ? 16 : (size == .medium ? 14 : 12)
    let titleArtistGap: Double = size == .large ? 4 : 2
    let timeW: Double = size == .large ? 52 : 44
    let title = LogicalRect(x: pad, y: strip.y + pad, width: strip.width - pad * 2, height: titleH)
    let artist = LogicalRect(
        x: pad,
        y: title.maxY + titleArtistGap,
        width: strip.width - pad * 2 - timeW - 8,
        height: artistH
    )
    let time = LogicalRect(
        x: strip.maxX - pad - timeW,
        y: artist.y,
        width: timeW,
        height: artistH
    )
    let keysY = artist.maxY + pad
    let previous = LogicalRect(x: pad, y: keysY, width: keys.width, height: keys.height)
    let play = LogicalRect(x: pad + keys.width + keys.gap, y: keysY, width: keys.width, height: keys.height)
    let next = LogicalRect(x: pad + (keys.width + keys.gap) * 2, y: keysY, width: keys.width, height: keys.height)
    let expand = LogicalRect(x: pad + (keys.width + keys.gap) * 3, y: keysY, width: keys.width, height: keys.height)
    let progress = LogicalRect(x: pad, y: keysY + keys.height + pad, width: strip.width - pad * 2, height: 2)
    return MiniDeckLayout(
        strip: strip,
        title: title,
        artist: artist,
        time: time,
        previous: previous,
        play: play,
        next: next,
        expand: expand,
        progress: progress
    )
}

/// Strip geometry. Progress runs the content width under the keys.
public struct MiniStripLayout: Equatable, Sendable {
    public var textX: Double
    public var textWidth: Double
    public var titleY: Double
    public var artistY: Double
    public var time: LogicalRect
    public var previous: LogicalRect
    public var play: LogicalRect
    public var next: LogicalRect
    public var expand: LogicalRect
    public var progress: LogicalRect
    public var seekHit: LogicalRect
}

public func miniStripLayout(size: MiniSize) -> MiniStripLayout {
    let window = miniWindowSize(layout: .strip, size: size)
    let pad: Double = 8
    let keys = miniKeyMetrics(size: size)
    let keysWidth = keys.width * 4 + keys.gap * 3
    let keysX = window.width - pad - keysWidth
    let seekH: Double = 8
    let keysY = max(4, (window.height - seekH - keys.height) / 2)
    let textX = window.height + 1 + pad
    let timeW: Double = size == .large ? 52 : 44
    let textWidth = max(keysX - pad - textX - timeW - 8, 8)
    let titleY: Double = size == .small ? 5 : 6
    let artistY: Double = titleY + miniTitlePointSize(size: size) + 2
    return MiniStripLayout(
        textX: textX,
        textWidth: textWidth,
        titleY: titleY,
        artistY: artistY,
        time: LogicalRect(x: keysX - pad - timeW, y: titleY, width: timeW, height: miniSecondaryPointSize(size: size) + 2),
        previous: LogicalRect(x: keysX, y: keysY, width: keys.width, height: keys.height),
        play: LogicalRect(x: keysX + keys.width + keys.gap, y: keysY, width: keys.width, height: keys.height),
        next: LogicalRect(x: keysX + (keys.width + keys.gap) * 2, y: keysY, width: keys.width, height: keys.height),
        expand: LogicalRect(x: keysX + (keys.width + keys.gap) * 3, y: keysY, width: keys.width, height: keys.height),
        progress: LogicalRect(x: textX, y: window.height - 3, width: window.width - pad - textX, height: 2),
        seekHit: LogicalRect(x: textX, y: window.height - seekH, width: window.width - pad - textX, height: seekH)
    )
}

/// Expand the painted key to its minimum hit target, kept on the integer grid.
public func miniHitRect(_ rect: LogicalRect, size: MiniSize) -> LogicalRect {
    let hit = miniKeyMetrics(size: size).hit
    let dx = max((hit - rect.width) / 2, 0)
    let dy = max((hit - rect.height) / 2, 0)
    return LogicalRect(x: rect.x - dx, y: rect.y - dy, width: rect.width + dx * 2, height: rect.height + dy * 2)
}

/// True when two logical rects share interior area.
public func miniRectsOverlap(_ a: LogicalRect, _ b: LogicalRect) -> Bool {
    a.minX < b.maxX && a.maxX > b.minX && a.minY < b.maxY && a.maxY > b.minY
}

/// What a Mini click is allowed to do. Background never resizes or hides the panel.
public enum MiniClickRole: String, Equatable, Sendable {
    case background
    case seek
    case previous
    case play
    case next
    case expand
}

/// Hit-test a Mini point in flipped coordinates.
public func miniClickRole(
    layout: MiniLayout,
    size: MiniSize,
    x: Double,
    y: Double,
    tileControlsVisible: Bool
) -> MiniClickRole {
    let window = miniWindowSize(layout: layout, size: size)
    switch layout {
    case .tile:
        if tileControlsVisible {
            let keys = miniTileControlRects(size: size)
            if miniHitRect(keys.previous, size: size).contains(x: x, y: y) { return .previous }
            if miniHitRect(keys.play, size: size).contains(x: x, y: y) { return .play }
            if miniHitRect(keys.next, size: size).contains(x: x, y: y) { return .next }
            if miniHitRect(keys.expand, size: size).contains(x: x, y: y) { return .expand }
        }
        if y >= window.height - 8 { return .seek }
        return .background
    case .deck:
        let layout = miniDeckLayout(size: size)
        if miniHitRect(layout.previous, size: size).contains(x: x, y: y) { return .previous }
        if miniHitRect(layout.play, size: size).contains(x: x, y: y) { return .play }
        if miniHitRect(layout.next, size: size).contains(x: x, y: y) { return .next }
        if miniHitRect(layout.expand, size: size).contains(x: x, y: y) { return .expand }
        if y >= layout.progress.y - 6 { return .seek }
        return .background
    case .strip:
        let layout = miniStripLayout(size: size)
        if miniHitRect(layout.previous, size: size).contains(x: x, y: y) { return .previous }
        if miniHitRect(layout.play, size: size).contains(x: x, y: y) { return .play }
        if miniHitRect(layout.next, size: size).contains(x: x, y: y) { return .next }
        if miniHitRect(layout.expand, size: size).contains(x: x, y: y) { return .expand }
        if layout.seekHit.contains(x: x, y: y) { return .seek }
        return .background
    }
}

/// Tile hover bar along the bottom. Title and artist sit above the keys.
public struct MiniTileHoverLayout: Equatable, Sendable {
    public var bar: LogicalRect
    public var title: LogicalRect
    public var artist: LogicalRect
    public var previous: LogicalRect
    public var play: LogicalRect
    public var next: LogicalRect
    public var expand: LogicalRect
}

public func miniTileHoverLayout(size: MiniSize) -> MiniTileHoverLayout {
    let window = miniWindowSize(layout: .tile, size: size)
    let keys = miniKeyMetrics(size: size)
    let pad: Double = 8
    let inset: Double = 4
    let titleH = miniTitlePointSize(size: size) + 3
    let artistH = miniSecondaryPointSize(size: size) + 3
    let barH = pad + titleH + 2 + artistH + 6 + keys.hit + pad
    let bar = LogicalRect(x: inset, y: window.height - inset - barH, width: window.width - inset * 2, height: barH)
    let title = LogicalRect(x: bar.x + pad, y: bar.y + pad, width: bar.width - pad * 2, height: titleH)
    let artist = LogicalRect(x: bar.x + pad, y: title.maxY + 2, width: bar.width - pad * 2, height: artistH)
    let play = keys.hit
    let side = keys.width
    let total = side * 3 + play + keys.gap * 3
    let x = bar.x + (bar.width - total) / 2
    let y = artist.maxY + 6
    return MiniTileHoverLayout(
        bar: bar,
        title: title,
        artist: artist,
        previous: LogicalRect(x: x, y: y + (play - side) / 2, width: side, height: side),
        play: LogicalRect(x: x + side + keys.gap, y: y, width: play, height: play),
        next: LogicalRect(x: x + side + keys.gap + play + keys.gap, y: y + (play - side) / 2, width: side, height: side),
        expand: LogicalRect(
            x: x + side + keys.gap + play + keys.gap + side + keys.gap,
            y: y + (play - keys.height) / 2,
            width: keys.width,
            height: keys.height
        )
    )
}

/// Tile hover controls, including expand, in flipped coordinates.
public func miniTileControlRects(size: MiniSize) -> (
    previous: LogicalRect, play: LogicalRect, next: LogicalRect, expand: LogicalRect
) {
    let layout = miniTileHoverLayout(size: size)
    return (layout.previous, layout.play, layout.next, layout.expand)
}

/// A stationary click must leave the Mini frame unchanged and on screen.
public func miniFrameAfterStationaryClick(
    frame: LogicalRect,
    layout: MiniLayout,
    size: MiniSize,
    screen: LogicalRect
) -> LogicalRect {
    let expected = miniWindowSize(layout: layout, size: size)
    var next = LogicalRect(x: frame.x, y: frame.y, width: expected.width, height: expected.height)
    if next.width < 1 || next.height < 1 {
        next.width = expected.width
        next.height = expected.height
    }
    if next.maxX > screen.maxX { next.x = screen.maxX - next.width }
    if next.maxY > screen.maxY { next.y = screen.maxY - next.height }
    if next.x < screen.minX { next.x = screen.minX }
    if next.y < screen.minY { next.y = screen.minY }
    return next
}

extension LogicalRect {
    public func contains(x: Double, y: Double) -> Bool {
        x >= minX && x <= maxX && y >= minY && y <= maxY
    }
}
