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
    var onUpdate: (() -> Void)?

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
        if let expiry = UserDefaults.standard.object(forKey: "ulm.spotify.expires") as? Date {
            expiresAt = expiry
        }
        connected = refreshToken != nil || accessToken != nil
        if connected {
            statusNote = "Spotify Queue is connected."
        }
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
        let expires = (json["expires_in"] as? Double) ?? 3600
        expiresAt = Date().addingTimeInterval(expires)
        UserDefaults.standard.set(expiresAt, forKey: "ulm.spotify.expires")
        connected = true
        statusNote = "Spotify Queue is connected."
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
                DispatchQueue.main.async { self.onUpdate?() }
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
