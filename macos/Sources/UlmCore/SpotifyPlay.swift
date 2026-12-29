import Foundation

/// Spotify Start/Resume Playback accepts at most this many track URIs.
public let spotifyPlayURILimit = 100

/// JSON body for `PUT /v1/me/player/play`.
public struct SpotifyPlayRequest: Equatable, Sendable {
    public var contextURI: String?
    public var uris: [String]
    public var offsetURI: String?
    public var offsetPosition: Int?

    public init(
        contextURI: String? = nil,
        uris: [String] = [],
        offsetURI: String? = nil,
        offsetPosition: Int? = nil
    ) {
        self.contextURI = contextURI
        self.uris = uris
        self.offsetURI = offsetURI
        self.offsetPosition = offsetPosition
    }

    public var jsonObject: [String: Any] {
        var body: [String: Any] = [:]
        if let contextURI, !contextURI.isEmpty {
            body["context_uri"] = contextURI
            if let offsetPosition {
                body["offset"] = ["position": offsetPosition]
            } else if let offsetURI, !offsetURI.isEmpty {
                body["offset"] = ["uri": offsetURI]
            }
        } else if !uris.isEmpty {
            body["uris"] = uris
        }
        return body
    }
}

/// What a QUEUE row click should do so playback keeps its context.
public enum SpotifyQueueClick: Equatable, Sendable {
    case none
    case play(SpotifyPlayRequest)
    case skip(Int)
}

/// Album, playlist, artist, and Liked Songs URIs can be sent as `context_uri`.
public func spotifyPlayableContextURI(_ uri: String) -> String? {
    let resolved = spotifyResolveContext(type: "", uri: uri)
    switch resolved.kind {
    case .playlist, .album, .artist:
        return resolved.uri
    case .collection:
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains(":collection") { return trimmed }
        return resolved.uri
    case .unknown:
        return nil
    }
}

/// Prefer the live player context, then the last listed context.
public func spotifyResolvedContextURI(playerURI: String, listURI: String) -> String {
    if let uri = spotifyPlayableContextURI(playerURI) { return uri }
    let resolvedPlayer = spotifyResolveContext(type: "", uri: playerURI)
    if resolvedPlayer.kind == .playlist || resolvedPlayer.kind == .album || resolvedPlayer.kind == .artist {
        return resolvedPlayer.uri
    }
    if let uri = spotifyPlayableContextURI(listURI) { return uri }
    let resolvedList = spotifyResolveContext(type: "", uri: listURI)
    if resolvedList.kind == .playlist || resolvedList.kind == .album || resolvedList.kind == .artist {
        return resolvedList.uri
    }
    return ""
}

func spotifySameTrack(_ lhs: String, _ rhs: String) -> Bool {
    let left = lhs.trimmingCharacters(in: .whitespacesAndNewlines)
    let right = rhs.trimmingCharacters(in: .whitespacesAndNewlines)
    if left.isEmpty || right.isEmpty { return false }
    if left == right { return true }
    guard let leftID = spotifyTrackID(from: left), let rightID = spotifyTrackID(from: right) else {
        return false
    }
    return leftID == rightID
}

func spotifyTrackURICount(_ uri: String, in items: [SpotifyQueueItem]) -> Int {
    items.filter { spotifySameTrack($0.uri, uri) }.count
}

/// Visible track URIs from `index` onward, capped at the play API limit.
public func spotifyPlayURIs(from items: [SpotifyQueueItem], startingAt index: Int) -> [String] {
    guard items.indices.contains(index) else { return [] }
    return items[index...]
        .map(\.uri)
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .prefix(spotifyPlayURILimit)
        .map { $0 }
}

/// Build the LIST-row play body. Keep the current context when it is known.
public func spotifyListPlayRequest(
    contextURI: String,
    items: [SpotifyQueueItem],
    index: Int
) -> SpotifyPlayRequest? {
    guard items.indices.contains(index) else { return nil }
    let uri = items[index].uri.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !uri.isEmpty else { return nil }
    let resolved = spotifyResolvedContextURI(playerURI: contextURI, listURI: contextURI)
    if let context = spotifyPlayableContextURI(resolved.isEmpty ? contextURI : resolved) {
        if spotifyTrackURICount(uri, in: items) > 1 {
            return SpotifyPlayRequest(contextURI: context, offsetPosition: index)
        }
        return SpotifyPlayRequest(contextURI: context, offsetURI: uri)
    }
    let uris = spotifyPlayURIs(from: items, startingAt: index)
    guard !uris.isEmpty else { return nil }
    return SpotifyPlayRequest(uris: uris)
}

/// Parse a freshly loaded playlist page, then build the LIST-row play body.
public func spotifyListPlayRequestAfterLoad(
    playerURI: String,
    listURI: String,
    pageJSON: Data,
    index: Int
) -> SpotifyPlayRequest? {
    guard let page = parseSpotifyPlaylistItemsJSON(pageJSON) else { return nil }
    let contextURI = spotifyResolvedContextURI(playerURI: playerURI, listURI: listURI)
    return spotifyListPlayRequest(contextURI: contextURI, items: page.items, index: index)
}

/// QUEUE row 0 is the current track. Later rows skip or play without dropping LIST.
public func spotifyQueueClick(
    contextURI: String,
    contextItems: [SpotifyQueueItem],
    queueRows: [SpotifyQueueItem],
    index: Int
) -> SpotifyQueueClick {
    guard queueRows.indices.contains(index) else { return .none }
    if index == 0 { return .none }
    let uri = queueRows[index].uri.trimmingCharacters(in: .whitespacesAndNewlines)
    if let context = spotifyPlayableContextURI(contextURI), !uri.isEmpty {
        if let match = contextItems.firstIndex(where: { spotifySameTrack($0.uri, uri) }) {
            if let request = spotifyListPlayRequest(
                contextURI: context,
                items: contextItems,
                index: match
            ) {
                return .play(request)
            }
        }
        return .skip(index)
    }
    let uris = spotifyPlayURIs(from: queueRows, startingAt: index)
    guard !uris.isEmpty else { return .none }
    return .play(SpotifyPlayRequest(uris: uris))
}

/// Keep LIST on the last readable context only while a refresh is in flight.
/// A finished fetch always swaps, even when the new context cannot be listed.
public func spotifyKeepDisplayedContextList(
    current: SpotifyContextList,
    incomingContextURI: String,
    incomingListReady: Bool,
    incomingUnavailable: Bool = false
) -> Bool {
    guard current.hasList else { return false }
    if incomingUnavailable { return false }
    if incomingListReady { return false }
    _ = incomingContextURI
    return true
}

/// Spotify pads `/me/player/queue` with the current track repeated when
/// playback has no album, playlist, or artist context. Collapse that trailing
/// run so QUEUE does not fill with identical rows.
public func collapseSpotifyQueuePadding(_ queue: SpotifyQueue) -> SpotifyQueue {
    guard let current = queue.currentlyPlaying else { return queue }
    var upcoming = queue.upcoming
    guard upcoming.count >= 2 else { return queue }
    let padURI = upcoming.last?.uri ?? ""
    guard spotifySameTrack(padURI, current.uri) else { return queue }
    var run = 0
    for item in upcoming.reversed() {
        if spotifySameTrack(item.uri, current.uri) {
            run += 1
        } else {
            break
        }
    }
    let allPadding = upcoming.allSatisfy { spotifySameTrack($0.uri, current.uri) }
    guard allPadding || run >= 3 else { return queue }
    upcoming.removeLast(run)
    return SpotifyQueue(currentlyPlaying: current, upcoming: upcoming)
}
