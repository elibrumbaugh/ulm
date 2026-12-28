import CryptoKit
import Foundation
import Security

/// Loopback redirect used by Spotify PKCE. Register this exact URI.
public let spotifyRedirectURI = "http://127.0.0.1:43821/callback"
public let spotifyLoopbackPort: UInt16 = 43821
public let spotifyOAuthScopes =
    "user-read-playback-state user-read-currently-playing user-modify-playback-state user-library-read user-library-modify playlist-read-private playlist-read-collaborative"

/// Scopes required for search, queue edits, likes, and playlist lists.
public let spotifyRequiredScopes: [String] = [
    "user-read-playback-state",
    "user-read-currently-playing",
    "user-modify-playback-state",
    "user-library-read",
    "user-library-modify",
    "playlist-read-private",
    "playlist-read-collaborative",
]

/// True when a stored grant is missing any companion scope added after the first login.
public func spotifyScopesNeedReconnect(_ granted: String?) -> Bool {
    let have = Set(
        (granted ?? "")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    )
    if have.isEmpty { return false }
    return spotifyRequiredScopes.contains { !have.contains($0) }
}

/// Track id from a `spotify:track:…` URI.
public func spotifyTrackID(from uri: String) -> String? {
    let parts = uri.split(separator: ":")
    guard parts.count >= 3, parts[0] == "spotify", parts[1] == "track" else { return nil }
    let id = String(parts[2])
    return id.isEmpty ? nil : id
}

/// One Spotify queue row.
public struct SpotifyQueueItem: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var durationSecs: Double?
    public var uri: String

    public init(title: String, artist: String, durationSecs: Double? = nil, uri: String = "") {
        self.title = title
        self.artist = artist
        self.durationSecs = durationSecs
        self.uri = uri
    }

    public var displayTitle: String {
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if artist.isEmpty { return title }
        return "\(title) — \(artist)"
    }
}

/// Currently playing track plus upcoming queue items.
public struct SpotifyQueue: Equatable, Sendable {
    public var currentlyPlaying: SpotifyQueueItem?
    public var upcoming: [SpotifyQueueItem]

    public init(currentlyPlaying: SpotifyQueueItem? = nil, upcoming: [SpotifyQueueItem] = []) {
        self.currentlyPlaying = currentlyPlaying
        self.upcoming = upcoming
    }

    public var rows: [SpotifyQueueItem] {
        if let currentlyPlaying {
            return [currentlyPlaying] + upcoming
        }
        return upcoming
    }
}

/// PKCE verifier / challenge pair.
public struct PKCEPair: Equatable, Sendable {
    public var verifier: String
    public var challenge: String

    public init(verifier: String, challenge: String) {
        self.verifier = verifier
        self.challenge = challenge
    }
}

/// RFC 7636 unreserved alphabet for the code verifier.
public func pkceVerifier(from bytes: [UInt8]) -> String {
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    let source = bytes.isEmpty ? [UInt8](repeating: 1, count: 64) : bytes
    var chars: [Character] = []
    chars.reserveCapacity(64)
    for i in 0..<64 {
        chars.append(alphabet[Int(source[i % source.count]) % alphabet.count])
    }
    return String(chars)
}

/// S256 challenge: BASE64URL(SHA256(verifier)).
public func pkceChallengeS256(_ verifier: String) -> String {
    let digest = SHA256.hash(data: Data(verifier.utf8))
    return Data(digest).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

/// Fresh PKCE pair using the system RNG.
public func makePKCEPair() -> PKCEPair {
    var bytes = [UInt8](repeating: 0, count: 64)
    let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    if status != errSecSuccess {
        bytes = (0..<64).map { UInt8(($0 * 17 + 31) % 255) }
    }
    let verifier = pkceVerifier(from: bytes)
    return PKCEPair(verifier: verifier, challenge: pkceChallengeS256(verifier))
}

/// Spotify authorize URL for PKCE.
public func spotifyAuthorizeURL(
    clientID: String,
    challenge: String,
    state: String,
    redirectURI: String = spotifyRedirectURI
) -> URL? {
    var parts = URLComponents(string: "https://accounts.spotify.com/authorize")
    parts?.queryItems = [
        URLQueryItem(name: "client_id", value: clientID),
        URLQueryItem(name: "response_type", value: "code"),
        URLQueryItem(name: "redirect_uri", value: redirectURI),
        URLQueryItem(name: "code_challenge_method", value: "S256"),
        URLQueryItem(name: "code_challenge", value: challenge),
        URLQueryItem(name: "state", value: state),
        URLQueryItem(name: "scope", value: spotifyOAuthScopes),
    ]
    return parts?.url
}

/// Parse `GET /v1/me/player/queue` JSON.
public func parseSpotifyQueueJSON(_ data: Data) -> SpotifyQueue? {
    guard
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
        return nil
    }
    let current = (root["currently_playing"] as? [String: Any]).flatMap(parseSpotifyTrack)
    let upcoming = (root["queue"] as? [[String: Any]] ?? []).compactMap(parseSpotifyTrack)
    if current == nil && upcoming.isEmpty && root["currently_playing"] == nil && root["queue"] == nil {
        return nil
    }
    return collapseSpotifyQueuePadding(
        SpotifyQueue(currentlyPlaying: current, upcoming: upcoming)
    )
}

func parseSpotifyTrack(_ raw: [String: Any]) -> SpotifyQueueItem? {
    let title = (raw["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !title.isEmpty else { return nil }
    let artists = (raw["artists"] as? [[String: Any]] ?? [])
        .compactMap { $0["name"] as? String }
        .filter { !$0.isEmpty }
    let durationMs = raw["duration_ms"] as? Double ?? (raw["duration_ms"] as? Int).map(Double.init)
    return SpotifyQueueItem(
        title: title,
        artist: artists.joined(separator: ", "),
        durationSecs: durationMs.map { $0 / 1000 },
        uri: raw["uri"] as? String ?? ""
    )
}

/// Parse the loopback callback query.
public func parseOAuthCallback(_ url: URL) -> (code: String?, state: String?, error: String?) {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String? {
        items.first(where: { $0.name == name })?.value
    }
    return (value("code"), value("state"), value("error"))
}
