import Foundation

/// Playback context from `GET /v1/me/player`.
public struct SpotifyPlaybackContext: Equatable, Sendable {
    public var type: String
    public var uri: String
    public var currentURI: String
    public var currentTitle: String

    public init(type: String = "", uri: String = "", currentURI: String = "", currentTitle: String = "") {
        self.type = type
        self.uri = uri
        self.currentURI = currentURI
        self.currentTitle = currentTitle
    }

    public var id: String? {
        spotifyContextID(from: uri)
    }

    public var isPlaylist: Bool { type == "playlist" }
    public var isAlbum: Bool { type == "album" }
    public var canLoadList: Bool { (isPlaylist || isAlbum) && id != nil }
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

/// Parse `GET /v1/me/player`.
public func parseSpotifyPlayerJSON(_ data: Data) -> SpotifyPlaybackContext? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let context = root["context"] as? [String: Any]
    let item = root["item"] as? [String: Any]
    return SpotifyPlaybackContext(
        type: (context?["type"] as? String ?? "").lowercased(),
        uri: context?["uri"] as? String ?? "",
        currentURI: item?["uri"] as? String ?? "",
        currentTitle: item?["name"] as? String ?? ""
    )
}

/// Playlist or album id from a Spotify URI.
public func spotifyContextID(from uri: String) -> String? {
    let parts = uri.split(separator: ":")
    guard parts.count >= 3, parts[0] == "spotify" else { return nil }
    let kind = String(parts[1])
    guard kind == "playlist" || kind == "album" else { return nil }
    let id = String(parts[2])
    return id.isEmpty ? nil : id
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

/// Parse `GET /v1/playlists/{id}/items` or `/tracks`.
public func parseSpotifyPlaylistItemsJSON(_ data: Data, offset: Int = 0) -> SpotifyContextPage? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let rawItems = root["items"] as? [[String: Any]] ?? []
    let items = rawItems.compactMap { row -> SpotifyQueueItem? in
        if let track = row["track"] as? [String: Any] {
            return parseSpotifyTrack(track)
        }
        return parseSpotifyTrack(row)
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

/// Parse `GET /v1/albums/{id}/tracks`.
public func parseSpotifyAlbumTracksJSON(_ data: Data, offset: Int = 0) -> SpotifyContextPage? {
    parseSpotifyPlaylistItemsJSON(data, offset: offset)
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
    guard let cached, cached.contextURI == contextURI, cached.hasList else { return false }
    if let snapshotID, let cachedSnapshot = cached.snapshotID {
        return snapshotID == cachedSnapshot
    }
    return snapshotID == nil || cached.snapshotID == nil
}

/// Quiet fallback copy when Spotify will not expose the list.
public let spotifyContextUnavailableNote = "List unavailable — showing Up Next"

/// HTTP status codes that mean the context cannot be listed.
public func spotifyContextUnavailable(status: Int) -> Bool {
    status == 403 || status == 404
}
