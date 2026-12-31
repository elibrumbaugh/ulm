import Foundation

/// Loopback port for the YouTube Music browser bridge.
public let ytmBridgePort: UInt16 = 43822
public let ytmBridgeBaseURL = "http://127.0.0.1:43822"

/// One Up Next row from YouTube Music.
public struct YtmQueueItem: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var durationSecs: Double?
    public var videoId: String

    public init(title: String, artist: String, durationSecs: Double? = nil, videoId: String = "") {
        self.title = title
        self.artist = artist
        self.durationSecs = durationSecs
        self.videoId = videoId
    }

    public var displayTitle: String {
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if artist.isEmpty { return title }
        return "\(title) — \(artist)"
    }
}

/// Live YouTube Music state posted by the browser extension.
public struct YtmBridgeState: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var durationSecs: Double?
    public var elapsedSecs: Double?
    public var playing: Bool
    public var volume: Double?
    public var liked: Bool
    public var queue: [YtmQueueItem]
    public var currentIndex: Int?
    public var playlistTitle: String
    public var listUnavailable: Bool
    public var shuffle: Bool
    public var repeatMode: CompanionRepeatMode
    public var thumbnailURL: String

    public init(
        title: String = "",
        artist: String = "",
        album: String = "",
        durationSecs: Double? = nil,
        elapsedSecs: Double? = nil,
        playing: Bool = false,
        volume: Double? = nil,
        liked: Bool = false,
        queue: [YtmQueueItem] = [],
        currentIndex: Int? = nil,
        playlistTitle: String = "",
        listUnavailable: Bool = false,
        shuffle: Bool = false,
        repeatMode: CompanionRepeatMode = .off,
        thumbnailURL: String = ""
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSecs = durationSecs
        self.elapsedSecs = elapsedSecs
        self.playing = playing
        self.volume = volume
        self.liked = liked
        self.queue = queue
        self.currentIndex = currentIndex
        self.playlistTitle = playlistTitle
        self.listUnavailable = listUnavailable
        self.shuffle = shuffle
        self.repeatMode = repeatMode
        self.thumbnailURL = thumbnailURL
    }

    public var asExternalTrack: ExternalTrack? {
        guard !title.isEmpty else { return nil }
        return ExternalTrack(
            source: .youtubeMusic,
            title: title,
            artist: artist,
            album: album,
            durationSecs: durationSecs,
            positionSecs: elapsedSecs,
            playing: playing,
            volume: volume,
            liked: liked,
            shuffle: shuffle,
            repeatMode: repeatMode,
            artworkURL: ytmHighResThumbnail(thumbnailURL)
        )
    }
}

/// Command Ulm sends to the extension.
public struct YtmBridgeCommand: Equatable, Sendable {
    public var action: String
    public var index: Int?
    public var position: Double?
    public var volume: Double?

    public init(action: String, index: Int? = nil, position: Double? = nil, volume: Double? = nil) {
        self.action = action
        self.index = index
        self.position = position
        self.volume = volume
    }
}

/// Encode a bridge state payload.
public func encodeYtmBridgeState(_ state: YtmBridgeState) -> Data? {
    var queue: [[String: Any]] = []
    for item in state.queue {
        var row: [String: Any] = [
            "title": item.title,
            "artist": item.artist,
            "videoId": item.videoId,
        ]
        if let duration = item.durationSecs {
            row["duration"] = duration
        }
        queue.append(row)
    }
    var root: [String: Any] = [
        "type": "state",
        "title": state.title,
        "artist": state.artist,
        "album": state.album,
        "playing": state.playing,
        "liked": state.liked,
        "queue": queue,
        "playlistTitle": state.playlistTitle,
        "listUnavailable": state.listUnavailable,
        "shuffle": state.shuffle,
        "repeat": state.repeatMode.rawValue,
        "thumbnail": state.thumbnailURL,
    ]
    if let currentIndex = state.currentIndex {
        root["currentIndex"] = currentIndex
    }
    if let duration = state.durationSecs { root["duration"] = duration }
    if let elapsed = state.elapsedSecs { root["elapsed"] = elapsed }
    if let volume = state.volume { root["volume"] = volume }
    return try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
}

/// Decode a bridge state payload.
public func decodeYtmBridgeState(_ data: Data) -> YtmBridgeState? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let type = (root["type"] as? String) ?? "state"
    guard type == "state" else { return nil }
    let queue = (root["queue"] as? [[String: Any]] ?? []).compactMap { raw -> YtmQueueItem? in
        let title = (raw["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return nil }
        return YtmQueueItem(
            title: title,
            artist: raw["artist"] as? String ?? "",
            durationSecs: jsonDouble(raw["duration"]),
            videoId: raw["videoId"] as? String ?? ""
        )
    }
    return YtmBridgeState(
        title: (root["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
        artist: root["artist"] as? String ?? "",
        album: root["album"] as? String ?? "",
        durationSecs: jsonDouble(root["duration"]),
        elapsedSecs: jsonDouble(root["elapsed"]),
        playing: jsonBool(root["playing"]),
        volume: jsonDouble(root["volume"]),
        liked: jsonBool(root["liked"]),
        queue: queue,
        currentIndex: jsonInt(root["currentIndex"]),
        playlistTitle: sanitizedCompanionListTitle(root["playlistTitle"] as? String ?? "", fallback: ""),
        listUnavailable: jsonBool(root["listUnavailable"]),
        shuffle: jsonBool(root["shuffle"]),
        repeatMode: CompanionRepeatMode.fromYtm(root["repeat"] as? String),
        thumbnailURL: ytmHighResThumbnail(root["thumbnail"] as? String ?? "")
    )
}

/// Quiet fallback copy when the YouTube Music list cannot be read.
public let ytmListUnavailableNote = "YouTube Music doesn't share this list."

/// Identity of the LIST contents so a playlist or queue change can swap rows.
public func ytmListIdentity(_ state: YtmBridgeState) -> String {
    let ids = state.queue.map(\.videoId).joined(separator: ",")
    return "\(state.playlistTitle)|\(ids)|\(state.listUnavailable)"
}

/// True when LIST should replace its rows with the newly posted YTM state.
public func ytmShouldSwapList(previous: YtmBridgeState, next: YtmBridgeState) -> Bool {
    ytmListIdentity(previous) != ytmListIdentity(next)
}

/// Encode a command payload.
public func encodeYtmBridgeCommand(_ command: YtmBridgeCommand) -> Data? {
    var root: [String: Any] = [
        "type": "command",
        "action": command.action,
    ]
    if let index = command.index { root["index"] = index }
    if let position = command.position { root["position"] = position }
    if let volume = command.volume { root["volume"] = volume }
    return try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
}

/// Decode a command payload.
public func decodeYtmBridgeCommand(_ data: Data) -> YtmBridgeCommand? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    let type = (root["type"] as? String) ?? "command"
    guard type == "command" else { return nil }
    let action = (root["action"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !action.isEmpty else { return nil }
    return YtmBridgeCommand(
        action: action,
        index: jsonInt(root["index"]),
        position: jsonDouble(root["position"]),
        volume: jsonDouble(root["volume"])
    )
}

func jsonDouble(_ value: Any?) -> Double? {
    if let number = value as? Double { return number }
    if let number = value as? Int { return Double(number) }
    if let number = value as? NSNumber { return number.doubleValue }
    return nil
}

func jsonInt(_ value: Any?) -> Int? {
    if let number = value as? Int { return number }
    if let number = value as? Double { return Int(number) }
    if let number = value as? NSNumber { return number.intValue }
    return nil
}

func jsonBool(_ value: Any?) -> Bool {
    if let flag = value as? Bool { return flag }
    if let number = value as? NSNumber { return number.boolValue }
    if let text = value as? String {
        return ["true", "1", "yes"].contains(text.lowercased())
    }
    return false
}
