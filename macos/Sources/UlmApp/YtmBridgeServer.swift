import Foundation
import Network
import UlmCore

/// Localhost-only YouTube Music bridge. Binds 127.0.0.1 and never a public interface.
final class YtmBridgeServer {
    private(set) var connected = false
    private(set) var state = YtmBridgeState()
    private(set) var statusNote = "YouTube Music Bridge is idle."
    var onUpdate: (() -> Void)?

    private var listener: NWListener?
    private var lastSeen: Date?
    private var pending: [YtmBridgeCommand] = []
    private let queue = DispatchQueue(label: "design.ulm.ytm-bridge", qos: .utility)
    private var staleTimer: DispatchSourceTimer?

    var latestTrack: ExternalTrack? {
        connected ? state.asExternalTrack : nil
    }

    func start() {
        stop()
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredInterfaceType = .loopback
            let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: ytmBridgePort)!)
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    self?.statusNote = "YouTube Music Bridge could not listen: \(error.localizedDescription)"
                    DispatchQueue.main.async { self?.onUpdate?() }
                }
            }
            listener.start(queue: queue)
            self.listener = listener
            statusNote = "YouTube Music Bridge is waiting on 127.0.0.1:\(ytmBridgePort)."
            startStaleTimer()
        } catch {
            statusNote = "YouTube Music Bridge could not start."
        }
        onUpdate?()
    }

    func stop() {
        listener?.cancel()
        listener = nil
        staleTimer?.cancel()
        staleTimer = nil
        connected = false
        pending.removeAll()
    }

    func send(_ command: YtmBridgeCommand) {
        queue.async { [weak self] in
            self?.pending.append(command)
        }
    }

    private func startStaleTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if let lastSeen = self.lastSeen, Date().timeIntervalSince(lastSeen) > 3 {
                if self.connected {
                    self.connected = false
                    self.statusNote = "YouTube Music Bridge is waiting on 127.0.0.1:\(ytmBridgePort)."
                    DispatchQueue.main.async { self.onUpdate?() }
                }
            }
        }
        timer.resume()
        staleTimer = timer
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, _ in
            guard let self else { return }
            var next = buffer
            if let data { next.append(data) }
            if let request = HTTPRequest.parse(next) {
                self.respond(connection, request: request)
                return
            }
            if isComplete || next.count > 256 * 1024 {
                connection.cancel()
                return
            }
            self.receive(connection, buffer: next)
        }
    }

    private func respond(_ connection: NWConnection, request: HTTPRequest) {
        if request.method == "OPTIONS" {
            send(connection, status: 204, body: Data(), contentType: "text/plain")
            return
        }
        switch (request.method, request.path) {
        case ("GET", "/health"):
            send(connection, status: 200, body: Data("ok".utf8), contentType: "text/plain")
        case ("POST", "/state"):
            if let decoded = decodeYtmBridgeState(request.body) {
                state = decoded
                lastSeen = Date()
                connected = !decoded.title.isEmpty
                statusNote = connected
                    ? "YouTube Music Bridge is connected."
                    : "YouTube Music Bridge received an empty title."
                DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
            }
            send(connection, status: 204, body: Data(), contentType: "text/plain")
        case ("GET", "/command"):
            if pending.isEmpty {
                send(connection, status: 204, body: Data(), contentType: "text/plain")
            } else {
                let command = pending.removeFirst()
                let body = encodeYtmBridgeCommand(command) ?? Data("{}".utf8)
                send(connection, status: 200, body: body, contentType: "application/json")
            }
        default:
            send(connection, status: 404, body: Data("not found".utf8), contentType: "text/plain")
        }
    }

    private func send(_ connection: NWConnection, status: Int, body: Data, contentType: String) {
        let reason = status == 200 ? "OK" : status == 204 ? "No Content" : "Error"
        var header = "HTTP/1.1 \(status) \(reason)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
        header += "Access-Control-Allow-Headers: Content-Type\r\n"
        header += "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

private struct HTTPRequest {
    var method: String
    var path: String
    var body: Data

    static func parse(_ data: Data) -> HTTPRequest? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = data.subdata(in: data.startIndex..<headerEnd.lowerBound)
        guard let header = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = header.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0])
        let rawPath = String(parts[1])
        let path = rawPath.split(separator: "?").first.map(String.init) ?? rawPath
        var length = 0
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1)
            if pair.count == 2, pair[0].lowercased() == "content-length" {
                length = Int(pair[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        let bodyStart = headerEnd.upperBound
        let available = data.count - bodyStart
        if available < length { return nil }
        let body = data.subdata(in: bodyStart..<(bodyStart + length))
        return HTTPRequest(method: method, path: path, body: body)
    }
}
