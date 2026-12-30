import AppKit
import Foundation
import Network
import os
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
    private(set) var shuffle = false
    private(set) var repeatMode: CompanionRepeatMode = .off
    private(set) var contextList = SpotifyContextList()
    var onUpdate: (() -> Void)?
    private var contextCache: [String: SpotifyContextList] = [:]
    private var loadingContext = false
    private var loadingContextURI = ""
    private var loadingContextList = SpotifyContextList()
    private var contextLoadGeneration = 0
    private var lastLoggedContextURI = ""
    private var listPager = SpotifyListFetchCursor()
    private var queueRefreshInFlight = false
    private var playerRefreshInFlight = false
    private var rateLimitedUntil: Date?
    private var rateLimitAttempt = 0
    private var tokenWaiters: [(String?) -> Void] = []
    private var refreshingToken = false
    private var authFailed = false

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
        connected && !needsReconnect && !authFailed
    }

    /// Deterministic LIST rows for `--snapshot`. Does not touch the Keychain.
    func seedSnapshotList() {
        connected = true
        grantedScopes = spotifyOAuthScopes
        statusNote = "Spotify Queue is connected."
        shuffle = true
        repeatMode = .all
        playbackContext = SpotifyPlaybackContext(
            type: "album",
            uri: "spotify:album:inrainbows",
            currentURI: "spotify:track:nude",
            currentTitle: "Nude",
            shuffle: true,
            repeatMode: .all
        )
        contextList = SpotifyContextList(
            contextURI: "spotify:album:inrainbows",
            name: "In Rainbows",
            items: [
                SpotifyQueueItem(title: "15 Step", artist: "Radiohead", durationSecs: 237, uri: "spotify:track:15step"),
                SpotifyQueueItem(title: "Bodysnatchers", artist: "Radiohead", durationSecs: 242, uri: "spotify:track:body"),
                SpotifyQueueItem(title: "Nude", artist: "Radiohead", durationSecs: 255, uri: "spotify:track:nude"),
                SpotifyQueueItem(title: "Weird Fishes", artist: "Radiohead", durationSecs: 318, uri: "spotify:track:weird"),
                SpotifyQueueItem(title: "All I Need", artist: "Radiohead", durationSecs: 228, uri: "spotify:track:allineed"),
            ],
            total: 5,
            currentIndex: 2
        )
        queue = SpotifyQueue(
            currentlyPlaying: SpotifyQueueItem(title: "Nude", artist: "Radiohead", durationSecs: 255, uri: "spotify:track:nude"),
            upcoming: [
                SpotifyQueueItem(title: "Weird Fishes", artist: "Radiohead", durationSecs: 318, uri: "spotify:track:weird"),
            ]
        )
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
        shuffle = false
        repeatMode = .off
        contextList = SpotifyContextList()
        loadingContextList = SpotifyContextList()
        contextCache.removeAll()
        loadingContext = false
        loadingContextURI = ""
        contextLoadGeneration += 1
        lastLoggedContextURI = ""
        listPager = SpotifyListFetchCursor()
        queueRefreshInFlight = false
        playerRefreshInFlight = false
        rateLimitedUntil = nil
        rateLimitAttempt = 0
        authFailed = false
        statusNote = "Spotify Queue is disconnected."
        onUpdate?()
    }

    func startPolling() {
        guard connected else { return }
        stopPolling()
        let timer = DispatchSource.makeTimerSource(queue: queueQueue)
        timer.schedule(deadline: .now(), repeating: 4)
        timer.setEventHandler { [weak self] in
            self?.pollSpotify()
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
                self?.pollSpotify()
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

    private func pollSpotify() {
        if let until = rateLimitedUntil, until > Date() {
            return
        }
        refreshQueue()
        refreshPlayerAndContext()
    }

    private func noteRateLimit(retryAfter: String?) {
        rateLimitAttempt += 1
        let wait = spotifyRetryAfterSeconds(header: retryAfter, attempt: rateLimitAttempt)
        rateLimitedUntil = Date().addingTimeInterval(wait)
        spotifyLog.info("rate limited wait=\(wait, privacy: .public)s")
        DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
    }

    private func markReconnectNeeded() {
        connected = refreshToken != nil || accessToken != nil
        authFailed = true
        statusNote = "Reconnect Spotify"
        spotifyLog.error("token refresh failed")
        DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
    }

    private func refreshAccessTokenIfNeeded(force: Bool = false, completion: @escaping (String?) -> Void) {
        if !force, let accessToken, let expiresAt, expiresAt > Date().addingTimeInterval(30) {
            completion(accessToken)
            return
        }
        guard let refreshToken else {
            if force { markReconnectNeeded() }
            completion(force ? nil : accessToken)
            return
        }
        tokenWaiters.append(completion)
        if refreshingToken { return }
        refreshingToken = true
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
            guard let self else { return }
            let ok = self.storeTokenResponse(data: data, error: error, reconnectOnFailure: force)
            let token = ok ? self.accessToken : nil
            let waiters = self.tokenWaiters
            self.tokenWaiters.removeAll()
            self.refreshingToken = false
            for waiter in waiters {
                waiter(token)
            }
        }.resume()
    }

    @discardableResult
    private func storeTokenResponse(data: Data?, error: Error?, reconnectOnFailure: Bool = false) -> Bool {
        guard
            error == nil,
            let data,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let access = json["access_token"] as? String
        else {
            if reconnectOnFailure {
                markReconnectNeeded()
            } else {
                statusNote = "Spotify token exchange failed."
                DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
            }
            return false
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
        authFailed = false
        statusNote = needsReconnect
            ? "Reconnect Spotify to enable search, queue & likes."
            : "Spotify Queue is connected."
        stopListener()
        startPolling()
        DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
        return true
    }

    private func refreshQueue() {
        guard !queueRefreshInFlight else { return }
        if let until = rateLimitedUntil, until > Date() { return }
        queueRefreshInFlight = true
        refreshAccessTokenIfNeeded { [weak self] token in
            guard let self, let token else {
                self?.queueRefreshInFlight = false
                return
            }
            self.authorizedGET(path: "/v1/me/player/queue", token: token) { data, status in
                self.queueRefreshInFlight = false
                if status == 429 { return }
                if status == 204 || data == nil { return }
                if status == 401 {
                    self.markReconnectNeeded()
                    return
                }
                guard let data, let parsed = parseSpotifyQueueJSON(data) else { return }
                self.queue = parsed
                self.rateLimitAttempt = 0
                if let uri = parsed.currentlyPlaying?.uri, let id = spotifyTrackID(from: uri) {
                    self.currentTrackID = id
                    self.refreshSaved(id: id, token: token)
                }
                DispatchQueue.main.async { self.onUpdate?() }
            }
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
                self?.pollSpotify()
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
                    self.pollSpotify()
                }
            }
        }
    }

    func loadMoreContextIfNeeded(visibleEnd: Int) {
        guard let next = contextList.nextOffset, visibleEnd >= contextList.items.count - 8 else { return }
        let generation = contextLoadGeneration
        queueQueue.async { [weak self] in
            self?.fetchContextPage(offset: next, generation: generation)
        }
    }

    private func refreshPlayerAndContext() {
        guard !playerRefreshInFlight else { return }
        if let until = rateLimitedUntil, until > Date() { return }
        playerRefreshInFlight = true
        refreshAccessTokenIfNeeded { [weak self] token in
            guard let self, let token else {
                self?.playerRefreshInFlight = false
                return
            }
            self.authorizedGET(path: "/v1/me/player", token: token) { data, status in
                spotifyLog.debug("player status=\(status, privacy: .public)")
                if status == 429 {
                    self.playerRefreshInFlight = false
                    return
                }
                if status == 401 {
                    self.playerRefreshInFlight = false
                    self.markReconnectNeeded()
                    return
                }
                if status == 204 || data == nil {
                    self.playerRefreshInFlight = false
                    return
                }
                guard let data, let parsed = parseSpotifyPlayerJSON(data) else {
                    self.playerRefreshInFlight = false
                    return
                }
                self.playbackContext = parsed
                self.shuffle = parsed.shuffle
                self.repeatMode = parsed.repeatMode
                if let id = spotifyTrackID(from: parsed.currentURI) {
                    self.currentTrackID = id
                }
                self.loadContextList(for: parsed, token: token)
                self.playerRefreshInFlight = false
            }
        }
    }

    private func loadContextList(for context: SpotifyPlaybackContext, token: String) {
        let resolved = context.resolved
        let incomingURI = resolved.uri.isEmpty ? context.uri : resolved.uri
        if incomingURI != lastLoggedContextURI {
            spotifyLog.info(
                "context change from \(self.lastLoggedContextURI, privacy: .public) to \(incomingURI, privacy: .public) kind=\(resolved.kind.rawValue, privacy: .public) track=\(context.currentURI, privacy: .public)"
            )
            lastLoggedContextURI = incomingURI
        }
        guard resolved.canLoadList else {
            failContext(context, uri: incomingURI)
            return
        }
        if let cached = contextCache[incomingURI], cached.hasList {
            var reused = cached
            reused.currentIndex = spotifyCurrentTrackIndex(items: reused.items, currentURI: context.currentURI)
            contextList = reused
            loadingContextList = reused
            spotifyLog.info(
                "list cache hit uri=\(incomingURI, privacy: .public) items=\(reused.items.count, privacy: .public)"
            )
            DispatchQueue.main.async { self.onUpdate?() }
            refreshSnapshotIfNeeded(resolved: resolved, token: token, cached: cached)
            if let next = reused.nextOffset {
                listPager = SpotifyListFetchCursor(
                    generation: contextLoadGeneration,
                    contextURI: incomingURI,
                    nextOffset: next
                )
                fetchContextPage(offset: next, token: token, generation: contextLoadGeneration)
            }
            return
        }
        if !spotifySameContextURI(listPager.contextURI, incomingURI) {
            listPager = spotifyCancelListPager(cursor: listPager, newContextURI: incomingURI)
            contextLoadGeneration = listPager.generation
        }
        contextList = spotifyApplyContextListOutcome(
            current: contextList,
            incomingURI: incomingURI,
            outcome: .loading,
            currentURI: context.currentURI
        )
        DispatchQueue.main.async { self.onUpdate?() }
        fetchContextMetaAndFirstPage(context: context, resolved: resolved, token: token)
    }

    private func refreshSnapshotIfNeeded(
        resolved: SpotifyResolvedContext,
        token: String,
        cached: SpotifyContextList
    ) {
        guard resolved.kind == .playlist else { return }
        authorizedGET(path: "/v1/playlists/\(resolved.id)?fields=name,snapshot_id", token: token) { [weak self] data, status in
            guard let self else { return }
            if spotifyContextUnavailable(status: status) { return }
            guard let data, let meta = parseSpotifyPlaylistMetaJSON(data) else { return }
            if !spotifyContextCacheHit(cached: cached, contextURI: resolved.uri, snapshotID: meta.snapshotID) {
                self.contextCache[resolved.uri] = nil
                self.fetchContextMetaAndFirstPage(
                    context: self.playbackContext,
                    resolved: resolved,
                    token: token
                )
            }
        }
    }

    private func fetchContextMetaAndFirstPage(
        context: SpotifyPlaybackContext,
        resolved: SpotifyResolvedContext,
        token: String
    ) {
        if loadingContext, spotifySameContextURI(loadingContextURI, resolved.uri) {
            return
        }
        if !spotifySameContextURI(loadingContextURI, resolved.uri) {
            listPager = spotifyCancelListPager(cursor: listPager, newContextURI: resolved.uri)
            contextLoadGeneration = listPager.generation
        } else {
            contextLoadGeneration += 1
        }
        let generation = contextLoadGeneration
        listPager = SpotifyListFetchCursor(generation: generation, contextURI: resolved.uri, nextOffset: 0)
        loadingContext = true
        loadingContextURI = resolved.uri
        switch resolved.kind {
        case .playlist:
            authorizedGET(path: "/v1/playlists/\(resolved.id)?fields=name,snapshot_id", token: token) { [weak self] data, status in
                guard let self, self.contextLoadGeneration == generation else { return }
                spotifyLog.info(
                    "playlist meta status=\(status, privacy: .public) id=\(resolved.id, privacy: .public)"
                )
                let meta = data.flatMap(parseSpotifyPlaylistMetaJSON)
                if spotifyContextUnavailable(status: status) {
                    spotifyLog.info(
                        "playlist meta unavailable, trying items id=\(resolved.id, privacy: .public)"
                    )
                }
                self.beginLoadingContext(
                    uri: resolved.uri,
                    name: meta?.name ?? "Playlist",
                    snapshotID: meta?.snapshotID
                )
                self.fetchContextPage(offset: 0, token: token, generation: generation)
            }
        case .album:
            authorizedGET(path: "/v1/albums/\(resolved.id)", token: token) { [weak self] data, status in
                guard let self, self.contextLoadGeneration == generation else { return }
                spotifyLog.info(
                    "album meta status=\(status, privacy: .public) id=\(resolved.id, privacy: .public)"
                )
                if spotifyContextUnavailable(status: status) {
                    self.failContext(context, uri: resolved.uri, generation: generation)
                    return
                }
                let name = data.flatMap(parseSpotifyAlbumMetaJSON) ?? "Album"
                self.beginLoadingContext(uri: resolved.uri, name: name, snapshotID: nil)
                self.fetchContextPage(offset: 0, token: token, generation: generation)
            }
        case .artist:
            authorizedGET(path: "/v1/artists/\(resolved.id)", token: token) { [weak self] data, status in
                guard let self, self.contextLoadGeneration == generation else { return }
                spotifyLog.info(
                    "artist meta status=\(status, privacy: .public) id=\(resolved.id, privacy: .public)"
                )
                if spotifyContextUnavailable(status: status) {
                    self.failContext(context, uri: resolved.uri, generation: generation)
                    return
                }
                let name = data.flatMap(parseSpotifyAlbumMetaJSON) ?? "Artist"
                self.beginLoadingContext(uri: resolved.uri, name: name, snapshotID: nil)
                self.fetchContextPage(offset: 0, token: token, generation: generation)
            }
        case .collection:
            beginLoadingContext(uri: resolved.uri, name: "Liked Songs", snapshotID: nil)
            fetchContextPage(offset: 0, token: token, generation: generation)
        case .unknown:
            failContext(context, uri: resolved.uri, generation: generation)
        }
    }

    private func fetchContextPage(offset: Int, token: String? = nil, generation: Int? = nil) {
        let work = { [weak self] (token: String) in
            guard let self else { return }
            let generation = generation ?? self.contextLoadGeneration
            guard self.contextLoadGeneration == generation else { return }
            guard spotifyShouldApplyListPage(
                cursor: self.listPager,
                generation: generation,
                contextURI: self.loadingContextURI
            ) else { return }
            let resolved = self.playbackContext.resolved
            if offset > 0, self.loadingContextList.items.isEmpty, self.contextList.hasList {
                self.loadingContextList = self.contextList
            }
            switch resolved.kind {
            case .playlist:
                let path = spotifyPlaylistItemsPath(id: resolved.id, offset: offset)
                self.authorizedGET(path: path, token: token) { data, status in
                    guard self.contextLoadGeneration == generation else { return }
                    if status == 404 || status == 403 || self.playlistPageNeedsLegacyFallback(data: data, status: status) {
                        let legacy = spotifyPlaylistItemsPath(id: resolved.id, offset: offset, legacyTracks: true)
                        self.authorizedGET(path: legacy, token: token) { fallback, fallbackStatus in
                            self.finishContextPage(
                                data: fallback,
                                status: fallbackStatus,
                                offset: offset,
                                generation: generation
                            )
                        }
                        return
                    }
                    self.finishContextPage(data: data, status: status, offset: offset, generation: generation)
                }
            case .album:
                let path = "/v1/albums/\(resolved.id)/tracks?limit=50&offset=\(offset)"
                self.authorizedGET(path: path, token: token) { data, status in
                    self.finishContextPage(data: data, status: status, offset: offset, generation: generation)
                }
            case .collection:
                let path = "/v1/me/tracks?limit=50&offset=\(offset)"
                self.authorizedGET(path: path, token: token) { data, status in
                    self.finishContextPage(data: data, status: status, offset: offset, generation: generation)
                }
            case .artist:
                self.fetchArtistTracks(id: resolved.id, token: token, generation: generation)
            case .unknown:
                self.failContext(self.playbackContext, uri: resolved.uri, generation: generation)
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

    private func playlistPageNeedsLegacyFallback(data: Data?, status: Int) -> Bool {
        guard status == 200, let data, let page = parseSpotifyPlaylistItemsJSON(data) else {
            return false
        }
        guard page.items.isEmpty else { return false }
        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rawItems = root["items"] as? [[String: Any]],
            !rawItems.isEmpty
        else {
            return false
        }
        return true
    }

    private func fetchArtistTracks(id: String, token: String, generation: Int) {
        authorizedGET(path: "/v1/artists/\(id)/top-tracks", token: token) { [weak self] data, status in
            guard let self, self.contextLoadGeneration == generation else { return }
            if status == 200, let data, let page = parseSpotifyArtistTopTracksJSON(data), !page.items.isEmpty {
                self.finishArtistPage(page, generation: generation)
                return
            }
            let rawName = self.loadingContextList.name.replacingOccurrences(of: "\"", with: "")
            let query = "artist:\"\(rawName)\"".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let search = "/v1/search?q=\(query)&type=track&limit=10"
            self.authorizedGET(path: search, token: token) { searchData, searchStatus in
                guard self.contextLoadGeneration == generation else { return }
                spotifyLog.info(
                    "artist tracks status=\(status, privacy: .public) search=\(searchStatus, privacy: .public)"
                )
                if searchStatus == 200, let searchData, let page = parseSpotifyArtistSearchJSON(searchData), !page.items.isEmpty {
                    self.finishArtistPage(page, generation: generation)
                    return
                }
                self.failContext(self.playbackContext, uri: self.loadingContextURI, generation: generation)
            }
        }
    }

    private func finishArtistPage(_ page: SpotifyContextPage, generation: Int) {
        guard contextLoadGeneration == generation else { return }
        loadingContext = false
        var merged = mergeSpotifyContextPage(loadingContextList, page: page)
        contextList = spotifyApplyContextListOutcome(
            current: contextList,
            incomingURI: merged.contextURI,
            outcome: .ready(merged),
            currentURI: playbackContext.currentURI
        )
        merged = contextList
        loadingContextList = merged
        if merged.hasList {
            contextCache[merged.contextURI] = merged
        }
        spotifyLog.info(
            "artist list ready uri=\(merged.contextURI, privacy: .public) items=\(merged.items.count, privacy: .public)"
        )
        DispatchQueue.main.async { self.onUpdate?() }
    }

    private func finishContextPage(data: Data?, status: Int, offset: Int, generation: Int) {
        guard spotifyShouldApplyListPage(
            cursor: listPager,
            generation: generation,
            contextURI: loadingContextURI
        ) else { return }
        spotifyLog.info(
            "list page status=\(status, privacy: .public) offset=\(offset, privacy: .public) uri=\(self.loadingContextURI, privacy: .public)"
        )
        if status == 429 || status == 401 {
            loadingContext = false
            return
        }
        if spotifyContextUnavailable(status: status) {
            if offset == 0 { failContext(playbackContext, uri: loadingContextURI, generation: generation) }
            return
        }
        guard (200..<300).contains(status), let data else {
            if offset == 0 { failContext(playbackContext, uri: loadingContextURI, generation: generation) }
            return
        }
        let kind = playbackContext.resolved.kind
        let page: SpotifyContextPage?
        switch kind {
        case .album:
            page = parseSpotifyAlbumTracksJSON(data, offset: offset)
        case .collection:
            page = parseSpotifySavedTracksJSON(data, offset: offset)
        default:
            page = parseSpotifyPlaylistItemsJSON(data, offset: offset)
        }
        guard let page else {
            if offset == 0 { failContext(playbackContext, uri: loadingContextURI, generation: generation) }
            return
        }
        var merged = mergeSpotifyContextPage(loadingContextList, page: page)
        merged.unavailableNote = nil
        loadingContextList = merged
        contextList = spotifyApplyContextListOutcome(
            current: contextList,
            incomingURI: merged.contextURI,
            outcome: .ready(merged),
            currentURI: playbackContext.currentURI
        )
        if contextList.hasList {
            contextCache[contextList.contextURI] = contextList
        }
        listPager = spotifyAdvanceListPager(cursor: listPager, page: page)
        loadingContext = listPager.nextOffset != nil
        spotifyLog.info(
            "list items=\(self.contextList.items.count, privacy: .public) total=\(merged.total, privacy: .public) uri=\(merged.contextURI, privacy: .public)"
        )
        DispatchQueue.main.async { self.onUpdate?() }
        if let next = listPager.nextOffset {
            queueQueue.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, self.contextLoadGeneration == generation else { return }
                self.fetchContextPage(offset: next, generation: generation)
            }
        }
    }

    private func beginLoadingContext(uri: String, name: String, snapshotID: String?) {
        loadingContextList = SpotifyContextList(
            contextURI: uri,
            name: name,
            snapshotID: snapshotID
        )
        if spotifySameContextURI(contextList.contextURI, uri), contextList.hasList {
            var kept = contextList
            kept.name = name.isEmpty ? kept.name : name
            kept.snapshotID = snapshotID ?? kept.snapshotID
            contextList = kept
            loadingContextList = kept
        }
    }

    private func failContext(_ context: SpotifyPlaybackContext, uri: String, generation: Int? = nil) {
        if let generation, contextLoadGeneration != generation { return }
        loadingContext = false
        loadingContextURI = ""
        contextList = spotifyApplyContextListOutcome(
            current: contextList,
            incomingURI: uri.isEmpty ? context.resolved.uri : uri,
            outcome: .unavailable,
            currentURI: context.currentURI
        )
        spotifyLog.error(
            "list unavailable uri=\(self.contextList.contextURI, privacy: .public) track=\(context.currentURI, privacy: .public)"
        )
        DispatchQueue.main.async { self.onUpdate?() }
    }

    private func authorizedGET(
        path: String,
        token: String,
        retriedUnauthorized: Bool = false,
        rateAttempt: Int = 0,
        completion: @escaping (Data?, Int) -> Void
    ) {
        guard let url = URL(string: "https://api.spotify.com\(path)") else {
            completion(nil, 0)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            spotifyLog.debug("GET \(path, privacy: .public) status=\(status, privacy: .public)")
            if status == 429 {
                let header = http?.value(forHTTPHeaderField: "Retry-After")
                self.noteRateLimit(retryAfter: header)
                let wait = spotifyRetryAfterSeconds(header: header, attempt: rateAttempt)
                self.queueQueue.asyncAfter(deadline: .now() + wait) {
                    self.authorizedGET(
                        path: path,
                        token: token,
                        retriedUnauthorized: retriedUnauthorized,
                        rateAttempt: rateAttempt + 1,
                        completion: completion
                    )
                }
                return
            }
            if spotifyShouldRefreshAfterUnauthorized(status: status, alreadyRetried: retriedUnauthorized) {
                self.refreshAccessTokenIfNeeded(force: true) { fresh in
                    guard let fresh else {
                        completion(data, 401)
                        return
                    }
                    self.authorizedGET(
                        path: path,
                        token: fresh,
                        retriedUnauthorized: true,
                        rateAttempt: rateAttempt,
                        completion: completion
                    )
                }
                return
            }
            if status == 401 {
                self.markReconnectNeeded()
            } else if (200..<300).contains(status) || status == 204 {
                self.rateLimitAttempt = 0
            }
            completion(data, status)
        }.resume()
    }

    func seek(seconds: Double) {
        guard connected else { return }
        let ms = Int((max(seconds, 0) * 1000).rounded())
        authorized(path: "/v1/me/player/seek?position_ms=\(ms)", method: "PUT") { _ in }
    }

    func pausePlayback() {
        guard connected else { return }
        authorized(path: "/v1/me/player/pause", method: "PUT") { _ in }
    }

    func setShuffle(_ enabled: Bool) {
        guard webAPIPlaybackReady else { return }
        shuffle = enabled
        authorized(path: "/v1/me/player/shuffle?state=\(enabled ? "true" : "false")", method: "PUT") { [weak self] ok in
            guard let self, ok else { return }
            DispatchQueue.main.async { self.onUpdate?() }
        }
        onUpdate?()
    }

    func setRepeat(_ mode: CompanionRepeatMode) {
        guard webAPIPlaybackReady else { return }
        repeatMode = mode
        authorized(path: "/v1/me/player/repeat?state=\(mode.spotifyAPIValue)", method: "PUT") { [weak self] ok in
            guard let self, ok else { return }
            DispatchQueue.main.async { self.onUpdate?() }
        }
        onUpdate?()
    }

    func setVolume(fraction: Double) {
        guard connected else { return }
        let pct = Int((min(max(fraction, 0), 1) * 100).rounded())
        authorized(path: "/v1/me/player/volume?volume_percent=\(pct)", method: "PUT") { _ in }
    }

    var webAPIPlaybackReady: Bool {
        connected && !needsReconnect && !authFailed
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
            URLSession.shared.dataTask(with: request) { [weak self] _, response, _ in
                let http = response as? HTTPURLResponse
                let code = http?.statusCode ?? 0
                if code == 429 {
                    self?.noteRateLimit(retryAfter: http?.value(forHTTPHeaderField: "Retry-After"))
                    completion(false)
                    return
                }
                if code == 401 {
                    self?.refreshAccessTokenIfNeeded(force: true) { fresh in
                        guard let self, let fresh else {
                            completion(false)
                            return
                        }
                        var retry = request
                        retry.setValue("Bearer \(fresh)", forHTTPHeaderField: "Authorization")
                        URLSession.shared.dataTask(with: retry) { _, retryResponse, _ in
                            let retryCode = (retryResponse as? HTTPURLResponse)?.statusCode ?? 0
                            if retryCode == 401 { self.markReconnectNeeded() }
                            completion((200..<300).contains(retryCode) || retryCode == 204)
                        }.resume()
                    }
                    return
                }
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
            URLSession.shared.dataTask(with: request) { [weak self] _, response, _ in
                let http = response as? HTTPURLResponse
                let code = http?.statusCode ?? 0
                if code == 429 {
                    self?.noteRateLimit(retryAfter: http?.value(forHTTPHeaderField: "Retry-After"))
                    completion(false)
                    return
                }
                if code == 401 {
                    self?.refreshAccessTokenIfNeeded(force: true) { fresh in
                        guard let self, let fresh else {
                            completion(false)
                            return
                        }
                        var retry = request
                        retry.setValue("Bearer \(fresh)", forHTTPHeaderField: "Authorization")
                        URLSession.shared.dataTask(with: retry) { _, retryResponse, _ in
                            let retryCode = (retryResponse as? HTTPURLResponse)?.statusCode ?? 0
                            if retryCode == 401 { self.markReconnectNeeded() }
                            completion((200..<300).contains(retryCode) || retryCode == 204)
                        }.resume()
                    }
                    return
                }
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
