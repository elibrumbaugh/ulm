import Foundation

/// How the menu-bar extra writes the current song.
public enum MenuBarTitleStyle: String, CaseIterable, Sendable, Equatable {
    case title
    case artistTitle
    case titleArtist

    public var settingsLabel: String {
        switch self {
        case .title: return "Title"
        case .artistTitle: return "Artist – Title"
        case .titleArtist: return "Title – Artist"
        }
    }
}

/// Maximum width of the menu-bar song text, in points. The status item
/// reserves this slot so track changes do not reflow neighbouring extras.
public let menuBarTitleMaxWidthPoints: Double = 220

/// Separator between artist and title. An en dash, matching Ulm’s quiet chrome.
public let menuBarTitleSeparator = " – "

/// Ellipsis used when a title does not fit the reserved slot.
public let menuBarTitleEllipsis = "…"

/// Compose the untruncated menu-bar string. Missing artist or title drops
/// the separator so a lone field still reads cleanly.
public func formatMenuBarTitle(
    title: String?,
    artist: String?,
    style: MenuBarTitleStyle
) -> String {
    let trimmedTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedArtist = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    switch style {
    case .title:
        return trimmedTitle.isEmpty ? trimmedArtist : trimmedTitle
    case .artistTitle:
        if trimmedArtist.isEmpty { return trimmedTitle }
        if trimmedTitle.isEmpty { return trimmedArtist }
        return trimmedArtist + menuBarTitleSeparator + trimmedTitle
    case .titleArtist:
        if trimmedTitle.isEmpty { return trimmedArtist }
        if trimmedArtist.isEmpty { return trimmedTitle }
        return trimmedTitle + menuBarTitleSeparator + trimmedArtist
    }
}

/// Truncate `text` so `measure` reports at most `maxWidth`. Works in
/// extended grapheme clusters, so emoji, combining marks, and RTL runs
/// stay intact. Returns an empty string when nothing, not even the
/// ellipsis, can fit.
public func truncateMenuBarTitle(
    _ text: String,
    maxWidth: Double,
    ellipsis: String = menuBarTitleEllipsis,
    measure: (String) -> Double
) -> String {
    guard maxWidth.isFinite, maxWidth > 0 else { return "" }
    if text.isEmpty { return "" }
    if measure(text) <= maxWidth { return text }
    if measure(ellipsis) > maxWidth { return "" }

    let clusters = Array(text)
    var low = 0
    var high = clusters.count
    while low < high {
        let mid = (low + high + 1) / 2
        let candidate = String(clusters[0..<mid]) + ellipsis
        if measure(candidate) <= maxWidth {
            low = mid
        } else {
            high = mid - 1
        }
    }
    if low == 0 { return ellipsis }
    return String(clusters[0..<low]) + ellipsis
}

/// Menu-bar song text. Empty when nothing is current, so the extra can
/// collapse to the icon alone.
public func menuBarDisplayTitle(
    hasCurrentTrack: Bool,
    title: String?,
    artist: String?,
    style: MenuBarTitleStyle,
    maxWidth: Double = menuBarTitleMaxWidthPoints,
    measure: (String) -> Double
) -> String {
    guard hasCurrentTrack else { return "" }
    let formatted = formatMenuBarTitle(title: title, artist: artist, style: style)
    return truncateMenuBarTitle(formatted, maxWidth: maxWidth, measure: measure)
}

/// Header title for the status-item menu. Idle playback reads "Not playing".
public func menuBarHeaderTitle(hasTrack: Bool, title: String?) -> String {
    guard hasTrack else { return "Not playing" }
    let trimmed = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "Not playing" : trimmed
}

/// Second header line: artist, optional album, and source.
public func menuBarHeaderSubtitle(
    hasTrack: Bool,
    artist: String?,
    album: String?,
    source: String,
    includeAlbum: Bool
) -> String {
    guard hasTrack else { return "" }
    let trimmedArtist = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedAlbum = (album ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
    var parts: [String] = []
    if !trimmedArtist.isEmpty { parts.append(trimmedArtist) }
    if includeAlbum, !trimmedAlbum.isEmpty { parts.append(trimmedAlbum) }
    if !trimmedSource.isEmpty { parts.append(trimmedSource) }
    return parts.joined(separator: " · ")
}

/// Status-item menu width. Long names may grow the menu up to 320 pt.
public let menuBarMenuMinWidthPoints: Double = 240
public let menuBarMenuMaxWidthPoints: Double = 320

public func menuBarMenuWidth(contentWidth: Double) -> Double {
    min(max(contentWidth, menuBarMenuMinWidthPoints), menuBarMenuMaxWidthPoints)
}

/// Marquee timing for an overflowing header line.
public let menuBarMarqueeDelaySeconds: Double = 1.5
public let menuBarMarqueeFadePoints: Double = 14
public let menuBarMarqueePointsPerSecond: Double = 30
public let menuBarMarqueeEndPauseSeconds: Double = 1.0

public func menuBarShouldMarquee(
    reduceMotion: Bool,
    textWidth: Double,
    availableWidth: Double
) -> Bool {
    !reduceMotion && textWidth > availableWidth + 0.5 && availableWidth > 0
}

/// Disabled header line for the status-item menu: title, artist, source.
public func menuBarNowPlayingLine(
    title: String?,
    artist: String?,
    source: String
) -> String {
    let trimmedTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedArtist = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
    var parts: [String] = []
    if !trimmedTitle.isEmpty { parts.append(trimmedTitle) }
    if !trimmedArtist.isEmpty { parts.append(trimmedArtist) }
    if parts.isEmpty {
        return trimmedSource.isEmpty ? "Not playing" : trimmedSource
    }
    if !trimmedSource.isEmpty { parts.append(trimmedSource) }
    return parts.joined(separator: " · ")
}
