import Foundation

/// One Jump-to-Track hit.
public struct JumpHit: Equatable, Sendable {
    public var index: Int
    public var title: String
    public var subtitle: String
    public var uri: String
    public var durationSecs: Double?

    public init(
        index: Int,
        title: String,
        subtitle: String = "",
        uri: String = "",
        durationSecs: Double? = nil
    ) {
        self.index = index
        self.title = title
        self.subtitle = subtitle
        self.uri = uri
        self.durationSecs = durationSecs
    }

    public var displayTitle: String {
        let subtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if subtitle.isEmpty { return title }
        return "\(title) — \(subtitle)"
    }
}

/// Instant fuzzy filter over local playlist titles. Empty query returns every row.
public func fuzzyFilterPlaylist(query: String, titles: [String], subtitles: [String] = []) -> [JumpHit] {
    let needle = normalizeJumpQuery(query)
    var hits: [(score: Int, hit: JumpHit)] = []
    for (index, title) in titles.enumerated() {
        let subtitle = index < subtitles.count ? subtitles[index] : ""
        let haystack = normalizeJumpQuery("\(title) \(subtitle)")
        guard let score = fuzzyScore(needle: needle, haystack: haystack) else { continue }
        hits.append((score, JumpHit(index: index, title: title, subtitle: subtitle)))
    }
    hits.sort {
        if $0.score != $1.score { return $0.score > $1.score }
        return $0.hit.index < $1.hit.index
    }
    return hits.map(\.hit)
}

func normalizeJumpQuery(_ text: String) -> String {
    text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Higher is better. `nil` means no match. Empty needle matches everything.
func fuzzyScore(needle: String, haystack: String) -> Int? {
    if needle.isEmpty { return 0 }
    if haystack == needle { return 1_000 }
    if haystack.hasPrefix(needle) { return 800 }
    if haystack.contains(needle) { return 600 }

    var score = 0
    var cursor = haystack.startIndex
    var lastMatch: String.Index?
    for char in needle {
        guard let found = haystack[cursor...].firstIndex(of: char) else { return nil }
        score += 8
        if found == haystack.startIndex || haystack[haystack.index(before: found)] == " " {
            score += 6
        }
        if let lastMatch, haystack.index(after: lastMatch) == found {
            score += 4
        }
        lastMatch = found
        cursor = haystack.index(after: found)
    }
    return score
}

/// Parse Spotify `GET /v1/search?type=track` JSON into jump hits.
public func parseSpotifySearchJSON(_ data: Data) -> [JumpHit] {
    guard
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let tracks = root["tracks"] as? [String: Any],
        let items = tracks["items"] as? [[String: Any]]
    else {
        return []
    }
    return items.enumerated().compactMap { index, raw in
        guard let item = parseSpotifyTrack(raw) else { return nil }
        return JumpHit(
            index: index,
            title: item.title,
            subtitle: item.artist,
            uri: item.uri,
            durationSecs: item.durationSecs
        )
    }
}
