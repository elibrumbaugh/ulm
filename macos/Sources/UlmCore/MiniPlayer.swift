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

/// Logical Mini window size in points at 1×. Independent of tower scale.
public func miniWindowSize(layout: MiniLayout, size: MiniSize) -> (width: Double, height: Double) {
    switch (layout, size) {
    case (.tile, .small): return (96, 96)
    case (.tile, .medium): return (160, 160)
    case (.tile, .large): return (240, 240)
    case (.deck, .small): return (96, 140)
    case (.deck, .medium): return (160, 216)
    case (.deck, .large): return (240, 308)
    case (.strip, .small): return (220, 28)
    case (.strip, .medium): return (320, 40)
    case (.strip, .large): return (420, 56)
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
