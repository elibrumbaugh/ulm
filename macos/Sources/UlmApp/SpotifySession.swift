import AppKit
import Foundation
import Network
import Security
import UlmCore

/// Optional Spotify Web API session for the Up Next queue.
final class SpotifySession {
    private(set) var clientID: String
    private(set) var connected = false
    private(set) var queue = SpotifyQueue()
    private(set) var statusNote: String = "Spotify Queue is disconnected."
    private(set) var grantedScopes: String
    private(set) var currentTrackID: String?
    private(set) var currentTrackSaved = false
    private(set) var playbackContext = SpotifyPlaybackContext()
    private(set) var contextList = SpotifyContextList()
    var onUpdate: (() -> Void)?
    private var contextCache: [String: SpotifyContextList] = [:]
    private var loadingContext = false
    private var loadingContextList = SpotifyContextList()

    private var accessToken: String?
    private var refreshToken: String?
    private var expiresAt: Date?
    private var listener: NWListener?
    private var pendingVerifier: String?
    private var pendingState: String?
    private var pollTimer: DispatchSourceTimer?
    private let queueQueue = DispatchQueue(label: "design.ulm.spotify-queue", qos: .utility)
    private var lastTrackKey = ""

    init() {
        clientID = UserDefaults.standard.string(forKey: "ulm.spotify.clientID") ?? ""
        accessToken = KeychainStore.read("spotify.access")
        refreshToken = KeychainStore.read("spotify.refresh")
        grantedScopes = UserDefaults.standard.string(forKey: "ulm.spotify.scopes") ?? ""
        if let expiry = UserDefaults.standard.object(forKey: "ulm.spotify.expires") as? Date {
            expiresAt = expiry
        }
        connected = refreshToken != nil || accessToken != nil
        if connected {
            statusNote = needsReconnect
                ? "Reconnect Spotify to enable search, queue & likes."
                : "Spotify Queue is connected."
        }
    }

    var needsReconnect: Bool {
        connected && (grantedScopes.isEmpty || spotifyScopesNeedReconnect(grantedScopes))
    }

    var canSearchAndLibrary: Bool {
        connected && !needsReconnect
    }

    func setClientID(_ value: String) {
        clientID = value.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(clientID, forKey: "ulm.spotify.clientID")
    }

    func connect() {
        guard !clientID.isEmpty else {
            statusNote = "Enter a Spotify Client ID first."
            onUpdate?()
            return
        }
        let pkce = makePKCEPair()
        let state = UUID().uuidString
        pendingVerifier = pkce.verifier
        pendingState = state
        startListener()
        guard let url = spotifyAuthorizeURL(clientID: clientID, challenge: pkce.challenge, state: state) else {
            statusNote = "Could not build the Spotify authorize URL."
            onUpdate?()
            return
        }
        statusNote = "Waiting for Spotify login in the browser…"
        onUpdate?()
        NSWorkspace.shared.open(url)
    }

    func disconnect() {
        stopPolling()
        stopListener()
        accessToken = nil
        refreshToken = nil
        expiresAt = nil
        connected = false
        queue = SpotifyQueue()
        KeychainStore.delete("spotify.access")
        KeychainStore.delete("spotify.refresh")
        UserDefaults.standard.removeObject(forKey: "ulm.spotify.expires")
        UserDefaults.standard.removeObject(forKey: "ulm.spotify.scopes")
        grantedScopes = ""
        currentTrackID = nil
        currentTrackSaved = false
        playbackContext = SpotifyPlaybackContext()
        contextList = SpotifyContextList()
        loadingContextList = SpotifyContextList()
        contextCache.removeAll()
        statusNote = "Spotify Queue is disconnected."
        onUpdate?()
    }

    func startPolling() {
        guard connected else { return }
        stopPolling()
        let timer = DispatchSource.makeTimerSource(queue: queueQueue)
        timer.schedule(deadline: .now(), repeating: 4)
        timer.setEventHandler { [weak self] in
            self?.refreshQueue()
            self?.refreshPlayerAndContext()
        }
        timer.resume()
        pollTimer = timer
    }

    func stopPolling() {
        pollTimer?.cancel()
        pollTimer = nil
    }

    func refreshIfTrackChanged(_ track: ExternalTrack?) {
        let key = "\(track?.title ?? "")|\(track?.artist ?? "")"
        if key != lastTrackKey {
            lastTrackKey = key
            queueQueue.async { [weak self] in
                self?.refreshQueue()
                self?.refreshPlayerAndContext()
            }
        }
    }

    private func startListener() {
        stopListener()
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: spotifyLoopbackPort)!)
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    self?.statusNote = "Could not listen on \(spotifyRedirectURI): \(error.localizedDescription)"
                    DispatchQueue.main.async { self?.onUpdate?() }
                }
            }
            listener.start(queue: queueQueue)
            self.listener = listener
        } catch {
            statusNote = "Could not start the Spotify login listener."
            onUpdate?()
        }
    }

    private func stopListener() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queueQueue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let url = URL(string: "http://127.0.0.1:\(spotifyLoopbackPort)\(path)")
            let parsed = url.map(parseOAuthCallback) ?? (nil, nil, "invalid")
            let body: String
            if let error = parsed.error {
                self.statusNote = "Spotify login failed: \(error)"
                body = "Ulm could not connect Spotify Queue. You can close this tab."
            } else if parsed.state != self.pendingState {
                self.statusNote = "Spotify login state mismatch. Try Connect again."
                body = "Ulm rejected the Spotify login. You can close this tab."
            } else if let code = parsed.code, let verifier = self.pendingVerifier {
                body = "Spotify Queue is connected. You can close this tab and return to Ulm."
                self.exchange(code: code, verifier: verifier)
            } else {
                body = "Ulm did not receive a Spotify login code."
            }
            let response = """
            HTTP/1.1 200 OK\r
            Content-Type: text/plain; charset=utf-8\r
            Connection: close\r
            Content-Length: \(body.utf8.count)\r
            \r
            \(body)
            """
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
            DispatchQueue.main.async { self.onUpdate?() }
        }
    }

    private func exchange(code: String, verifier: String) {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "client_id": clientID,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": spotifyRedirectURI,
            "code_verifier": verifier,
        ]
        .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
        .joined(separator: "&")
        request.httpBody = Data(body.utf8)
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            self?.storeTokenResponse(data: data, error: error)
        }.resume()
    }

    private func refreshAccessTokenIfNeeded(completion: @escaping (String?) -> Void) {
        if let accessToken, let expiresAt, expiresAt > Date().addingTimeInterval(30) {
            completion(accessToken)
            return
        }
        guard let refreshToken else {
            completion(accessToken)
            return
        }
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
        ]
        .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
        .joined(separator: "&")
        request.httpBody = Data(body.utf8)
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            self?.storeTokenResponse(data: data, error: error)
            completion(self?.accessToken)
        }.resume()
    }

    private func storeTokenResponse(data: Data?, error: Error?) {
        guard
            error == nil,
            let data,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let access = json["access_token"] as? String
        else {
            statusNote = "Spotify token exchange failed."
            DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
            return
        }
        accessToken = access
        if let refresh = json["refresh_token"] as? String {
            refreshToken = refresh
            KeychainStore.write("spotify.refresh", refresh)
        }
        KeychainStore.write("spotify.access", access)
        if let scope = json["scope"] as? String, !scope.isEmpty {
            grantedScopes = scope
            UserDefaults.standard.set(scope, forKey: "ulm.spotify.scopes")
        }
        let expires = (json["expires_in"] as? Double) ?? 3600
        expiresAt = Date().addingTimeInterval(expires)
        UserDefaults.standard.set(expiresAt, forKey: "ulm.spotify.expires")
        connected = true
        statusNote = needsReconnect
            ? "Reconnect Spotify to enable search, queue & likes."
            : "Spotify Queue is connected."
        stopListener()
        startPolling()
        DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
    }

    private func refreshQueue() {
        refreshAccessTokenIfNeeded { [weak self] token in
            guard let self, let token else { return }
            var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/queue")!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: request) { data, response, _ in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 204 || data == nil {
                    return
                }
                if code == 401 {
                    self.connected = false
                    self.statusNote = "Spotify Queue needs to be reconnected."
                    DispatchQueue.main.async { self.onUpdate?() }
                    return
                }
                guard let data, let parsed = parseSpotifyQueueJSON(data) else { return }
                self.queue = parsed
                if let uri = parsed.currentlyPlaying?.uri, let id = spotifyTrackID(from: uri) {
                    self.currentTrackID = id
                    self.refreshSaved(id: id, token: token)
                }
                DispatchQueue.main.async { self.onUpdate?() }
            }.resume()
        }
    }

    func search(query: String, completion: @escaping ([JumpHit]) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSearchAndLibrary, !trimmed.isEmpty else {
            completion([])
            return
        }
        refreshAccessTokenIfNeeded { token in
            guard let token else {
                completion([])
                return
            }
            var parts = URLComponents(string: "https://api.spotify.com/v1/search")
            parts?.queryItems = [
                URLQueryItem(name: "q", value: trimmed),
                URLQueryItem(name: "type", value: "track"),
                URLQueryItem(name: "limit", value: "8"),
            ]
            guard let url = parts?.url else {
                completion([])
                return
            }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: request) { data, _, _ in
                let hits = data.map(parseSpotifySearchJSON) ?? []
                DispatchQueue.main.async { completion(hits) }
            }.resume()
        }
    }

    func play(uri: String) {
        play(SpotifyPlayRequest(uris: [uri]))
    }

    func play(_ request: SpotifyPlayRequest) {
        let body = request.jsonObject
        guard canSearchAndLibrary, !body.isEmpty else { return }
        authorizedJSON(path: "/v1/me/player/play", method: "PUT", body: body) { [weak self] _ in
            self?.queueQueue.async {
                self?.refreshQueue()
                self?.refreshPlayerAndContext()
            }
        }
    }

    func enqueue(uri: String) {
        guard canSearchAndLibrary, !uri.isEmpty else { return }
        let encoded = uri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? uri
        authorized(path: "/v1/me/player/queue?uri=\(encoded)", method: "POST") { [weak self] _ in
            self?.queueQueue.async { self?.refreshQueue() }
        }
    }

    func playQueueItem(at index: Int) {
        let rows = queue.rows
        let action = spotifyQueueClick(
            contextURI: resolvedContextURI(),
            contextItems: contextList.items,
            queueRows: rows,
            index: index
        )
        switch action {
        case .none:
            return
        case .play(let request):
            play(request)
        case .skip(let count):
            skipForward(count)
        }
    }

    func playListItem(at index: Int) {
        guard let request = spotifyListPlayRequest(
            contextURI: resolvedContextURI(),
            items: contextList.items,
            index: index
        ) else { return }
        play(request)
    }

    private func resolvedContextURI() -> String {
        spotifyResolvedContextURI(playerURI: playbackContext.uri, listURI: contextList.contextURI)
    }

    private func skipForward(_ count: Int) {
        guard canSearchAndLibrary, count > 0 else { return }
        authorized(path: "/v1/me/player/next", method: "POST") { [weak self] ok in
            guard let self, ok else { return }
            if count > 1 {
                self.skipForward(count - 1)
            } else {
                self.queueQueue.async {
                    self.refreshQueue()
                    self.refreshPlayerAndContext()
                }
            }
        }
    }

    func loadMoreContextIfNeeded(visibleEnd: Int) {
        guard let next = contextList.nextOffset, visibleEnd >= contextList.items.count - 8 else { return }
        queueQueue.async { [weak self] in
            self?.fetchContextPage(offset: next)
        }
    }

    private func refreshPlayerAndContext() {
        refreshAccessTokenIfNeeded { [weak self] token in
            guard let self, let token else { return }
            var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player")!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: request) { data, response, _ in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 204 || data == nil { return }
                guard let data, let parsed = parseSpotifyPlayerJSON(data) else { return }
                self.playbackContext = parsed
                if let id = spotifyTrackID(from: parsed.currentURI) {
                    self.currentTrackID = id
                }
                self.loadContextList(for: parsed, token: token)
            }.resume()
        }
    }

    private func loadContextList(for context: SpotifyPlaybackContext, token: String) {
        guard context.canLoadList, let id = context.id else {
            if keepDisplayedContextList(incomingURI: context.uri, incomingReady: false) {
                refreshDisplayedIndex(currentURI: context.currentURI)
                return
            }
            contextList = SpotifyContextList(
                contextURI: context.uri,
                unavailableNote: context.uri.isEmpty ? nil : spotifyContextUnavailableNote
            )
            DispatchQueue.main.async { self.onUpdate?() }
            return
        }
        if let cached = contextCache[context.uri], cached.hasList {
            var reused = cached
            reused.currentIndex = spotifyCurrentTrackIndex(items: reused.items, currentURI: context.currentURI)
            contextList = reused
            loadingContextList = reused
            DispatchQueue.main.async { self.onUpdate?() }
            refreshSnapshotIfNeeded(context: context, id: id, token: token, cached: cached)
            return
        }
        if contextList.hasList {
            refreshDisplayedIndex(currentURI: context.currentURI)
        }
        fetchContextMetaAndFirstPage(context: context, id: id, token: token)
    }

    private func keepDisplayedContextList(incomingURI: String, incomingReady: Bool) -> Bool {
        spotifyKeepDisplayedContextList(
            current: contextList,
            incomingContextURI: incomingURI,
            incomingListReady: incomingReady
        )
    }

    private func refreshDisplayedIndex(currentURI: String) {
        var kept = contextList
        kept.currentIndex = spotifyCurrentTrackIndex(items: kept.items, currentURI: currentURI)
        contextList = kept
        DispatchQueue.main.async { self.onUpdate?() }
    }

    private func refreshSnapshotIfNeeded(
        context: SpotifyPlaybackContext,
        id: String,
        token: String,
        cached: SpotifyContextList
    ) {
        guard context.isPlaylist else { return }
        authorizedGET(path: "/v1/playlists/\(id)?fields=name,snapshot_id", token: token) { [weak self] data, status in
            guard let self else { return }
            if spotifyContextUnavailable(status: status) { return }
            guard let data, let meta = parseSpotifyPlaylistMetaJSON(data) else { return }
            if !spotifyContextCacheHit(cached: cached, contextURI: context.uri, snapshotID: meta.snapshotID) {
                self.contextCache[context.uri] = nil
                self.fetchContextMetaAndFirstPage(context: context, id: id, token: token)
            }
        }
    }

    private func fetchContextMetaAndFirstPage(context: SpotifyPlaybackContext, id: String, token: String) {
        guard !loadingContext else { return }
        loadingContext = true
        if context.isPlaylist {
            authorizedGET(path: "/v1/playlists/\(id)?fields=name,snapshot_id", token: token) { [weak self] data, status in
                guard let self else { return }
                if spotifyContextUnavailable(status: status) {
                    self.failContext(context)
                    return
                }
                let meta = data.flatMap(parseSpotifyPlaylistMetaJSON)
                self.beginLoadingContext(
                    uri: context.uri,
                    name: meta?.name ?? "Playlist",
                    snapshotID: meta?.snapshotID
                )
                self.fetchContextPage(offset: 0, token: token)
            }
        } else {
            authorizedGET(path: "/v1/albums/\(id)", token: token) { [weak self] data, status in
                guard let self else { return }
                if spotifyContextUnavailable(status: status) {
                    self.failContext(context)
                    return
                }
                let name = data.flatMap(parseSpotifyAlbumMetaJSON) ?? "Album"
                self.beginLoadingContext(uri: context.uri, name: name, snapshotID: nil)
                self.fetchContextPage(offset: 0, token: token)
            }
        }
    }

    private func fetchContextPage(offset: Int, token: String? = nil) {
        let work = { [weak self] (token: String) in
            guard let self else { return }
            guard let id = self.playbackContext.id else {
                self.loadingContext = false
                return
            }
            if offset > 0, self.loadingContextList.items.isEmpty, self.contextList.hasList {
                self.loadingContextList = self.contextList
            }
            let path: String
            if self.playbackContext.isPlaylist {
                path = "/v1/playlists/\(id)/items?limit=50&offset=\(offset)"
            } else {
                path = "/v1/albums/\(id)/tracks?limit=50&offset=\(offset)"
            }
            self.authorizedGET(path: path, token: token) { data, status in
                if self.playbackContext.isPlaylist, status == 404 {
                    self.authorizedGET(
                        path: "/v1/playlists/\(id)/tracks?limit=50&offset=\(offset)",
                        token: token
                    ) { fallback, fallbackStatus in
                        self.finishContextPage(data: fallback, status: fallbackStatus, offset: offset)
                    }
                    return
                }
                self.finishContextPage(data: data, status: status, offset: offset)
            }
        }
        if let token {
            work(token)
        } else {
            refreshAccessTokenIfNeeded { token in
                guard let token else { return }
                work(token)
            }
        }
    }

    private func finishContextPage(data: Data?, status: Int, offset: Int) {
        loadingContext = false
        if spotifyContextUnavailable(status: status) {
            if offset == 0 { failContext(playbackContext) }
            return
        }
        guard let data else { return }
        let page = playbackContext.isPlaylist
            ? parseSpotifyPlaylistItemsJSON(data, offset: offset)
            : parseSpotifyAlbumTracksJSON(data, offset: offset)
        guard let page else { return }
        var merged = mergeSpotifyContextPage(loadingContextList, page: page)
        merged.currentIndex = spotifyCurrentTrackIndex(
            items: merged.items,
            currentURI: playbackContext.currentURI
        )
        merged.unavailableNote = nil
        loadingContextList = merged
        if merged.hasList {
            contextList = merged
            contextCache[merged.contextURI] = merged
        }
        DispatchQueue.main.async { self.onUpdate?() }
    }

    private func beginLoadingContext(uri: String, name: String, snapshotID: String?) {
        loadingContextList = SpotifyContextList(
            contextURI: uri,
            name: name,
            snapshotID: snapshotID
        )
        if contextList.contextURI == uri, contextList.hasList {
            var kept = contextList
            kept.name = name.isEmpty ? kept.name : name
            kept.snapshotID = snapshotID ?? kept.snapshotID
            contextList = kept
            loadingContextList = kept
        }
    }

    private func failContext(_ context: SpotifyPlaybackContext) {
        loadingContext = false
        if keepDisplayedContextList(incomingURI: context.uri, incomingReady: false) {
            refreshDisplayedIndex(currentURI: context.currentURI)
            return
        }
        contextList = SpotifyContextList(
            contextURI: context.uri,
            unavailableNote: spotifyContextUnavailableNote
        )
        DispatchQueue.main.async { self.onUpdate?() }
    }

    private func authorizedGET(
        path: String,
        token: String,
        completion: @escaping (Data?, Int) -> Void
    ) {
        guard let url = URL(string: "https://api.spotify.com\(path)") else {
            completion(nil, 0)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            completion(data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }.resume()
    }

    func seek(seconds: Double) {
        guard connected else { return }
        let ms = Int((max(seconds, 0) * 1000).rounded())
        authorized(path: "/v1/me/player/seek?position_ms=\(ms)", method: "PUT") { _ in }
    }

    func setVolume(fraction: Double) {
        guard connected else { return }
        let pct = Int((min(max(fraction, 0), 1) * 100).rounded())
        authorized(path: "/v1/me/player/volume?volume_percent=\(pct)", method: "PUT") { _ in }
    }

    var webAPIPlaybackReady: Bool {
        connected && !needsReconnect
    }

    func toggleSaved() {
        guard canSearchAndLibrary, let id = currentTrackID else { return }
        let method = currentTrackSaved ? "DELETE" : "PUT"
        authorized(path: "/v1/me/tracks?ids=\(id)", method: method) { [weak self] ok in
            guard let self, ok else { return }
            self.currentTrackSaved.toggle()
            DispatchQueue.main.async { self.onUpdate?() }
        }
    }

    private func refreshSaved(id: String, token: String) {
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/tracks/contains?ids=\(id)")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard
                let data,
                let flags = try? JSONSerialization.jsonObject(with: data) as? [Bool],
                let saved = flags.first
            else { return }
            self?.currentTrackSaved = saved
            DispatchQueue.main.async { self?.onUpdate?() }
        }.resume()
    }

    private func authorized(path: String, method: String, completion: @escaping (Bool) -> Void) {
        refreshAccessTokenIfNeeded { token in
            guard let token, let url = URL(string: "https://api.spotify.com\(path)") else {
                completion(false)
                return
            }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: request) { _, response, _ in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                completion((200..<300).contains(code) || code == 204)
            }.resume()
        }
    }

    private func authorizedJSON(
        path: String,
        method: String,
        body: [String: Any],
        completion: @escaping (Bool) -> Void
    ) {
        refreshAccessTokenIfNeeded { token in
            guard let token, let url = URL(string: "https://api.spotify.com\(path)") else {
                completion(false)
                return
            }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            URLSession.shared.dataTask(with: request) { _, response, _ in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                completion((200..<300).contains(code) || code == 204)
            }.resume()
        }
    }
}

enum KeychainStore {
    static let service = "design.ulm.player"

    static func write(_ account: String, _ value: String) {
        delete(account)
        let payload = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: payload,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
