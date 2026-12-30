import Foundation
import os

/// Shared Spotify companion logger. Read with:
/// `log show --predicate 'subsystem == "design.ulm.player"'`
public let spotifyLog = Logger(subsystem: "design.ulm.player", category: "spotify")

/// What a playback context can load into LIST.
public enum SpotifyContextKind: String, Equatable, Sendable {
    case playlist
    case album
    case artist
    case collection
    case unknown
}

/// Canonical context after URI and type normalisation.
public struct SpotifyResolvedContext: Equatable, Sendable {
    public var kind: SpotifyContextKind
    public var id: String
    public var uri: String

    public init(kind: SpotifyContextKind = .unknown, id: String = "", uri: String = "") {
        self.kind = kind
        self.id = id
        self.uri = uri
    }

    public var canLoadList: Bool { kind != .unknown }
}

/// Playback context from `GET /v1/me/player`.
public struct SpotifyPlaybackContext: Equatable, Sendable {
    public var type: String
    public var uri: String
    public var currentURI: String
    public var currentTitle: String
    public var shuffle: Bool
    public var repeatMode: CompanionRepeatMode
    public var albumImages: [SpotifyAlbumImage]

    public init(
        type: String = "",
        uri: String = "",
        currentURI: String = "",
        currentTitle: String = "",
        shuffle: Bool = false,
        repeatMode: CompanionRepeatMode = .off,
        albumImages: [SpotifyAlbumImage] = []
    ) {
        self.type = type
        self.uri = uri
        self.currentURI = currentURI
        self.currentTitle = currentTitle
        self.shuffle = shuffle
        self.repeatMode = repeatMode
        self.albumImages = albumImages
    }

    public var resolved: SpotifyResolvedContext {
        spotifyResolveContext(type: type, uri: uri)
    }

    public var id: String? {
        let resolved = resolved
        return resolved.id.isEmpty ? nil : resolved.id
    }

    public var isPlaylist: Bool { resolved.kind == .playlist }
    public var isAlbum: Bool { resolved.kind == .album }
    public var isArtist: Bool { resolved.kind == .artist }
    public var isCollection: Bool { resolved.kind == .collection }
    public var canLoadList: Bool { resolved.canLoadList }
}

/// One page of playlist or album tracks.
public struct SpotifyContextPage: Equatable, Sendable {
    public var items: [SpotifyQueueItem]
    public var total: Int
    public var offset: Int
    public var nextOffset: Int?
    public var snapshotID: String?

    public init(
        items: [SpotifyQueueItem] = [],
        total: Int = 0,
        offset: Int = 0,
        nextOffset: Int? = nil,
        snapshotID: String? = nil
    ) {
        self.items = items
        self.total = total
        self.offset = offset
        self.nextOffset = nextOffset
        self.snapshotID = snapshotID
    }
}

/// Cached full or partial context list.
public struct SpotifyContextList: Equatable, Sendable {
    public var contextURI: String
    public var name: String
    public var snapshotID: String?
    public var items: [SpotifyQueueItem]
    public var total: Int
    public var nextOffset: Int?
    public var currentIndex: Int?
    public var unavailableNote: String?

    public init(
        contextURI: String = "",
        name: String = "",
        snapshotID: String? = nil,
        items: [SpotifyQueueItem] = [],
        total: Int = 0,
        nextOffset: Int? = nil,
        currentIndex: Int? = nil,
        unavailableNote: String? = nil
    ) {
        self.contextURI = contextURI
        self.name = name
        self.snapshotID = snapshotID
        self.items = items
        self.total = total
        self.nextOffset = nextOffset
        self.currentIndex = currentIndex
        self.unavailableNote = unavailableNote
    }

    public var hasList: Bool { unavailableNote == nil && !items.isEmpty }
}

/// Canonical Liked Songs URI used as a LIST cache key.
public let spotifyLikedSongsURI = "spotify:collection:liked"

/// Quiet fallback copy when Spotify will not expose the list.
public let spotifyContextUnavailableNote =
    "Spotify doesn't share this playlist with apps. Showing queue."

/// Resolve a player context type and URI into a loadable LIST source.
public func spotifyResolveContext(type: String, uri: String) -> SpotifyResolvedContext {
    let kindHint = type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let raw = uri.trimmingCharacters(in: .whitespacesAndNewlines)
    if raw.isEmpty {
        if kindHint.isEmpty || kindHint == "collection" {
            return SpotifyResolvedContext(kind: .collection, id: "liked", uri: spotifyLikedSongsURI)
        }
        return SpotifyResolvedContext()
    }
    if let parsed = spotifyParseContextURI(raw) {
        return parsed
    }
    if kindHint == "collection" || raw.contains(":collection") {
        return SpotifyResolvedContext(kind: .collection, id: "liked", uri: spotifyLikedSongsURI)
    }
    if kindHint == "playlist" || kindHint == "album" || kindHint == "artist",
       let id = raw.split(separator: "/").last.map(String.init),
       !id.isEmpty,
       !id.contains(":")
    {
        let kind = SpotifyContextKind(rawValue: kindHint) ?? .unknown
        return SpotifyResolvedContext(kind: kind, id: id, uri: "spotify:\(kindHint):\(id)")
    }
    return SpotifyResolvedContext(kind: .unknown, id: "", uri: raw)
}

/// Parse playlist, album, artist, collection, user-scoped, and open.spotify.com URIs.
public func spotifyParseContextURI(_ uri: String) -> SpotifyResolvedContext? {
    let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return nil }
    if let fromURL = spotifyParseOpenURL(trimmed) {
        return fromURL
    }
    let parts = trimmed.split(separator: ":").map(String.init)
    guard parts.first == "spotify", parts.count >= 2 else { return nil }
    if parts.count >= 3, parts[1] == "playlist" || parts[1] == "album" || parts[1] == "artist" {
        let id = parts[2]
        guard !id.isEmpty else { return nil }
        let kind = SpotifyContextKind(rawValue: parts[1]) ?? .unknown
        return SpotifyResolvedContext(kind: kind, id: id, uri: "spotify:\(parts[1]):\(id)")
    }
    if parts.count >= 4, parts[1] == "user" {
        if parts[3] == "playlist", parts.count >= 5, !parts[4].isEmpty {
            return SpotifyResolvedContext(
                kind: .playlist,
                id: parts[4],
                uri: "spotify:playlist:\(parts[4])"
            )
        }
        if parts[3] == "collection" {
            return SpotifyResolvedContext(kind: .collection, id: "liked", uri: spotifyLikedSongsURI)
        }
    }
    if parts[1] == "collection" {
        return SpotifyResolvedContext(kind: .collection, id: "liked", uri: spotifyLikedSongsURI)
    }
    return nil
}

func spotifyParseOpenURL(_ value: String) -> SpotifyResolvedContext? {
    guard let url = URL(string: value), let host = url.host?.lowercased() else { return nil }
    guard host == "open.spotify.com" || host == "play.spotify.com" else { return nil }
    let parts = url.path.split(separator: "/").map(String.init)
    guard parts.count >= 2 else { return nil }
    let kindName = parts[0]
    let id = parts[1]
    guard !id.isEmpty else { return nil }
    guard kindName == "playlist" || kindName == "album" || kindName == "artist" else { return nil }
    let kind = SpotifyContextKind(rawValue: kindName) ?? .unknown
    return SpotifyResolvedContext(kind: kind, id: id, uri: "spotify:\(kindName):\(id)")
}

/// True when two context URIs name the same playlist, album, artist, or Liked Songs.
public func spotifySameContextURI(_ lhs: String, _ rhs: String) -> Bool {
    let left = spotifyResolveContext(type: "", uri: lhs)
    let right = spotifyResolveContext(type: "", uri: rhs)
    if left.kind != .unknown, right.kind != .unknown {
        return left.kind == right.kind && left.id == right.id
    }
    return lhs.trimmingCharacters(in: .whitespacesAndNewlines)
        == rhs.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Parse `GET /v1/me/player`.
public func parseSpotifyPlayerJSON(_ data: Data) -> SpotifyPlaybackContext? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let context = root["context"] as? [String: Any]
    let item = root["item"] as? [String: Any]
    let album = item?["album"] as? [String: Any]
    let rawURI = (context?["uri"] as? String)
        ?? (context?["href"] as? String)
        ?? ""
    return SpotifyPlaybackContext(
        type: (context?["type"] as? String ?? "").lowercased(),
        uri: rawURI,
        currentURI: item?["uri"] as? String ?? "",
        currentTitle: item?["name"] as? String ?? "",
        shuffle: jsonBool(root["shuffle_state"]),
        repeatMode: CompanionRepeatMode.fromSpotify(root["repeat_state"] as? String),
        albumImages: parseSpotifyAlbumImages(album?["images"])
    )
}

/// Playlist or album id from a Spotify URI.
public func spotifyContextID(from uri: String) -> String? {
    guard let parsed = spotifyParseContextURI(uri) else { return nil }
    guard parsed.kind == .playlist || parsed.kind == .album else { return nil }
    return parsed.id.isEmpty ? nil : parsed.id
}

/// Parse playlist metadata for name and snapshot.
public func parseSpotifyPlaylistMetaJSON(_ data: Data) -> (name: String, snapshotID: String?)? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let name = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !name.isEmpty else { return nil }
    return (name, root["snapshot_id"] as? String)
}

/// Parse album metadata for the title.
public func parseSpotifyAlbumMetaJSON(_ data: Data) -> String? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let name = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return name.isEmpty ? nil : name
}

/// Track object from a playlist row, saved-track row, or bare track.
public func spotifyTrackObject(from row: [String: Any]) -> [String: Any]? {
    if let item = row["item"] as? [String: Any] {
        return item
    }
    if let track = row["track"] as? [String: Any] {
        return track
    }
    if row["name"] != nil {
        return row
    }
    return nil
}

/// Parse `GET /v1/playlists/{id}/items`, `/tracks`, or `/v1/me/tracks`.
public func parseSpotifyPlaylistItemsJSON(_ data: Data, offset: Int = 0) -> SpotifyContextPage? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let rawItems = root["items"] as? [[String: Any]] ?? []
    let items = rawItems.compactMap { row -> SpotifyQueueItem? in
        guard let track = spotifyTrackObject(from: row) else { return nil }
        return parseSpotifyTrack(track)
    }
    let total = jsonInt(root["total"]) ?? items.count
    let pageOffset = jsonInt(root["offset"]) ?? offset
    let next = root["next"] as? String
    let nextOffset: Int?
    if next != nil {
        nextOffset = pageOffset + rawItems.count
    } else if pageOffset + rawItems.count < total {
        nextOffset = pageOffset + rawItems.count
    } else {
        nextOffset = nil
    }
    return SpotifyContextPage(
        items: items,
        total: total,
        offset: pageOffset,
        nextOffset: nextOffset,
        snapshotID: root["snapshot_id"] as? String
    )
}

/// Parse `GET /v1/albums/{id}/tracks` and keep Spotify's disc then track order.
public func parseSpotifyAlbumTracksJSON(_ data: Data, offset: Int = 0) -> SpotifyContextPage? {
    guard var page = parseSpotifyPlaylistItemsJSON(data, offset: offset) else { return nil }
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return page
    }
    let rawItems = root["items"] as? [[String: Any]] ?? []
    let ranked = rawItems.enumerated().compactMap { index, row -> (Int, Int, Int, SpotifyQueueItem)? in
        guard let track = spotifyTrackObject(from: row), let item = parseSpotifyTrack(track) else {
            return nil
        }
        let disc = jsonInt(track["disc_number"]) ?? 1
        let number = jsonInt(track["track_number"]) ?? (index + 1)
        return (disc, number, index, item)
    }
    if ranked.contains(where: { $0.0 != 1 || $0.1 != $0.2 + 1 }) {
        page.items = ranked.sorted {
            if $0.0 != $1.0 { return $0.0 < $1.0 }
            if $0.1 != $1.1 { return $0.1 < $1.1 }
            return $0.2 < $1.2
        }.map(\.3)
    }
    return page
}

/// Parse `GET /v1/me/tracks`.
public func parseSpotifySavedTracksJSON(_ data: Data, offset: Int = 0) -> SpotifyContextPage? {
    parseSpotifyPlaylistItemsJSON(data, offset: offset)
}

/// Parse `GET /v1/artists/{id}/top-tracks`.
public func parseSpotifyArtistTopTracksJSON(_ data: Data) -> SpotifyContextPage? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let rawItems = root["tracks"] as? [[String: Any]] ?? []
    let items = rawItems.compactMap(parseSpotifyTrack)
    return SpotifyContextPage(items: items, total: items.count, offset: 0, nextOffset: nil)
}

/// Parse artist search hits into a context page.
public func parseSpotifyArtistSearchJSON(_ data: Data) -> SpotifyContextPage? {
    let hits = parseSpotifySearchJSON(data)
    let items = hits.map {
        SpotifyQueueItem(
            title: $0.title,
            artist: $0.subtitle,
            durationSecs: $0.durationSecs,
            uri: $0.uri
        )
    }
    return SpotifyContextPage(items: items, total: items.count, offset: 0, nextOffset: nil)
}

/// Current `/items` path, with the legacy `/tracks` path as a fallback.
public func spotifyPlaylistItemsPath(id: String, offset: Int, limit: Int = 50, legacyTracks: Bool = false) -> String {
    let leaf = legacyTracks ? "tracks" : "items"
    return "/v1/playlists/\(id)/\(leaf)?limit=\(limit)&offset=\(offset)"
}

/// Index of the currently playing URI, matching the first occurrence.
public func spotifyCurrentTrackIndex(items: [SpotifyQueueItem], currentURI: String) -> Int? {
    let needle = currentURI.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return nil }
    if let exact = items.firstIndex(where: { $0.uri == needle }) {
        return exact
    }
    guard let id = spotifyTrackID(from: needle) else { return nil }
    return items.firstIndex(where: { spotifyTrackID(from: $0.uri) == id })
}

/// Merge a newly fetched page into an existing list, keeping order.
public func mergeSpotifyContextPage(_ list: SpotifyContextList, page: SpotifyContextPage) -> SpotifyContextList {
    var next = list
    if page.offset <= 0 {
        next.items = page.items
    } else if page.offset == next.items.count {
        next.items.append(contentsOf: page.items)
    } else if page.offset < next.items.count {
        let keep = Array(next.items.prefix(page.offset))
        next.items = keep + page.items
    } else {
        next.items.append(contentsOf: page.items)
    }
    next.total = max(page.total, next.items.count)
    next.nextOffset = page.nextOffset
    if let snapshot = page.snapshotID {
        next.snapshotID = snapshot
    }
    return next
}

/// True when a cached list can be reused for this context and snapshot.
public func spotifyContextCacheHit(
    cached: SpotifyContextList?,
    contextURI: String,
    snapshotID: String?
) -> Bool {
    guard let cached, spotifySameContextURI(cached.contextURI, contextURI), cached.hasList else {
        return false
    }
    if let snapshotID, let cachedSnapshot = cached.snapshotID {
        return snapshotID == cachedSnapshot
    }
    return snapshotID == nil || cached.snapshotID == nil
}

/// HTTP status codes that mean the context cannot be listed.
public func spotifyContextUnavailable(status: Int) -> Bool {
    status == 403 || status == 404
}

/// Result of a finished LIST fetch for the current playback context.
public enum SpotifyListFetchOutcome: Equatable, Sendable {
    case loading
    case ready(SpotifyContextList)
    case unavailable
}

/// Seconds to wait after HTTP 429. Honors Retry-After, then exponential backoff.
public func spotifyRetryAfterSeconds(header: String?, attempt: Int) -> TimeInterval {
    let trimmed = (header ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if let seconds = TimeInterval(trimmed), seconds > 0 {
        return min(seconds, 120)
    }
    let backoff = pow(2.0, Double(max(attempt, 0)))
    return min(max(backoff, 1), 32)
}

/// True when a 401 should refresh the token once and retry the same request.
public func spotifyShouldRefreshAfterUnauthorized(status: Int, alreadyRetried: Bool) -> Bool {
    status == 401 && !alreadyRetried
}

/// Cursor for progressive LIST paging. A context change bumps `generation`.
public struct SpotifyListFetchCursor: Equatable, Sendable {
    public var generation: Int
    public var contextURI: String
    public var nextOffset: Int?

    public init(generation: Int = 0, contextURI: String = "", nextOffset: Int? = nil) {
        self.generation = generation
        self.contextURI = contextURI
        self.nextOffset = nextOffset
    }
}

/// Keep a page only when it still belongs to the live context fetch.
public func spotifyShouldApplyListPage(
    cursor: SpotifyListFetchCursor,
    generation: Int,
    contextURI: String
) -> Bool {
    cursor.generation == generation && spotifySameContextURI(cursor.contextURI, contextURI)
}

/// Advance the pager after a page lands. Nil next offset means paging is done.
public func spotifyAdvanceListPager(
    cursor: SpotifyListFetchCursor,
    page: SpotifyContextPage
) -> SpotifyListFetchCursor {
    var next = cursor
    next.nextOffset = page.nextOffset
    return next
}

/// Drop in-flight pages when playback moves to another context.
public func spotifyCancelListPager(
    cursor: SpotifyListFetchCursor,
    newContextURI: String
) -> SpotifyListFetchCursor {
    SpotifyListFetchCursor(
        generation: cursor.generation + 1,
        contextURI: newContextURI,
        nextOffset: nil
    )
}

/// Hold auto-scroll for a few seconds after the user scrolls the playlist.
public let companionManualScrollHoldSecs: TimeInterval = 3

/// Auto-scroll the playing row only when the user has not just scrolled.
public func companionShouldAutoScrollNowPlaying(
    now: TimeInterval,
    lastManualScrollAt: TimeInterval?,
    hold: TimeInterval = companionManualScrollHoldSecs
) -> Bool {
    guard let lastManualScrollAt else { return true }
    return now - lastManualScrollAt >= hold
}

/// Apply a LIST fetch outcome. Retention only covers the in-flight gap.
public func spotifyApplyContextListOutcome(
    current: SpotifyContextList,
    incomingURI: String,
    outcome: SpotifyListFetchOutcome,
    currentURI: String = ""
) -> SpotifyContextList {
    switch outcome {
    case .loading:
        if spotifyKeepDisplayedContextList(
            current: current,
            incomingContextURI: incomingURI,
            incomingListReady: false
        ) {
            var kept = current
            kept.currentIndex = spotifyCurrentTrackIndex(items: kept.items, currentURI: currentURI)
            return kept
        }
        return current
    case .ready(var list):
        list.unavailableNote = nil
        list.currentIndex = spotifyCurrentTrackIndex(items: list.items, currentURI: currentURI)
        return list
    case .unavailable:
        return SpotifyContextList(
            contextURI: incomingURI,
            unavailableNote: spotifyContextUnavailableNote
        )
    }
}
