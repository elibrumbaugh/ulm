import Foundation

/// Repeat cycle used by the compact chrome.
public enum RepeatCycle: Int, Equatable, Sendable {
    case off = 0
    case one = 1
    case all = 2

    public func cycled() -> RepeatCycle {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// Transport state mirrored from the core.
public enum TransportState: Int, Equatable, Sendable {
    case stopped = 0
    case playing = 1
    case paused = 2
}

/// One playlist row as the shell displays it.
public struct PlaylistRow: Equatable, Sendable {
    public var title: String
    public var path: String
    public var durationSecs: Double?

    public init(title: String, path: String, durationSecs: Double? = nil) {
        self.title = title
        self.path = path
        self.durationSecs = durationSecs
    }
}

/// Shell-side playlist and transport cache. The core remains the source of
/// truth; this model is what tests and the UI reason about between FFI reads.
public struct TransportModel: Equatable, Sendable {
    public var rows: [PlaylistRow]
    public var currentIndex: Int?
    public var selectedIndex: Int?
    public var state: TransportState
    public var shuffle: Bool
    public var repeatMode: RepeatCycle
    public var volume: Double
    public var positionSecs: Double
    public var durationSecs: Double?

    public init(
        rows: [PlaylistRow] = [],
        currentIndex: Int? = nil,
        selectedIndex: Int? = nil,
        state: TransportState = .stopped,
        shuffle: Bool = false,
        repeatMode: RepeatCycle = .off,
        volume: Double = 1,
        positionSecs: Double = 0,
        durationSecs: Double? = nil
    ) {
        self.rows = rows
        self.currentIndex = currentIndex
        self.selectedIndex = selectedIndex
        self.state = state
        self.shuffle = shuffle
        self.repeatMode = repeatMode
        self.volume = volume
        self.positionSecs = positionSecs
        self.durationSecs = durationSecs
    }

    public var isEmpty: Bool { rows.isEmpty }

    public mutating func replace(with rows: [PlaylistRow]) {
        self.rows = rows
        currentIndex = rows.isEmpty ? nil : 0
        selectedIndex = currentIndex
        state = .stopped
        positionSecs = 0
        durationSecs = currentIndex.flatMap { rows[$0].durationSecs }
    }

    public mutating func append(_ incoming: [PlaylistRow]) {
        let wasEmpty = rows.isEmpty
        rows.append(contentsOf: incoming)
        if wasEmpty, !rows.isEmpty {
            currentIndex = 0
            selectedIndex = 0
            durationSecs = rows[0].durationSecs
        }
    }

    public mutating func removeSelected() {
        guard let index = selectedIndex, rows.indices.contains(index) else { return }
        rows.remove(at: index)
        if rows.isEmpty {
            currentIndex = nil
            selectedIndex = nil
            state = .stopped
            positionSecs = 0
            durationSecs = nil
            return
        }
        if let current = currentIndex {
            if current == index {
                currentIndex = min(index, rows.count - 1)
                state = .stopped
                positionSecs = 0
            } else if current > index {
                currentIndex = current - 1
            }
        }
        selectedIndex = min(index, rows.count - 1)
        durationSecs = currentIndex.flatMap { rows[$0].durationSecs }
    }

    public mutating func clear() {
        rows.removeAll()
        currentIndex = nil
        selectedIndex = nil
        state = .stopped
        positionSecs = 0
        durationSecs = nil
    }

    public mutating func moveSelection(_ delta: Int) {
        guard !rows.isEmpty else { return }
        let start = selectedIndex ?? currentIndex ?? 0
        selectedIndex = min(max(start + delta, 0), rows.count - 1)
    }

    public mutating func playSelected() {
        guard let index = selectedIndex, rows.indices.contains(index) else { return }
        currentIndex = index
        state = .playing
        positionSecs = 0
        durationSecs = rows[index].durationSecs
    }

    public mutating func play() {
        if currentIndex == nil, !rows.isEmpty {
            currentIndex = 0
            selectedIndex = 0
        }
        if currentIndex != nil {
            state = .playing
        }
    }

    public mutating func pause() {
        if state == .playing {
            state = .paused
        }
    }

    public mutating func togglePlayPause() {
        if state == .playing {
            pause()
        } else {
            play()
        }
    }

    public mutating func stop() {
        state = .stopped
        positionSecs = 0
    }

    public mutating func next() {
        guard let current = currentIndex, !rows.isEmpty else { return }
        if current + 1 < rows.count {
            currentIndex = current + 1
        } else if repeatMode != .off {
            currentIndex = 0
        } else {
            return
        }
        selectedIndex = currentIndex
        positionSecs = 0
        durationSecs = currentIndex.flatMap { rows[$0].durationSecs }
        if state == .stopped {
            state = .playing
        }
    }

    public mutating func previous() {
        guard let current = currentIndex, !rows.isEmpty else { return }
        if current > 0 {
            currentIndex = current - 1
        } else if repeatMode != .off {
            currentIndex = rows.count - 1
        } else {
            positionSecs = 0
            return
        }
        selectedIndex = currentIndex
        positionSecs = 0
        durationSecs = currentIndex.flatMap { rows[$0].durationSecs }
    }

    public mutating func seek(by delta: Double) {
        let duration = durationSecs ?? 0
        positionSecs = min(max(positionSecs + delta, 0), max(duration, 0))
    }

    public mutating func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
    }

    public var currentTitle: String {
        guard let index = currentIndex, rows.indices.contains(index) else {
            return "ULM"
        }
        return rows[index].title
    }
}

/// Format seconds as `MM:SS`. Negative values become `--:--`.
public func formatClock(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "--:--" }
    let total = Int(seconds.rounded(.towardZero))
    return String(format: "%02d:%02d", total / 60, total % 60)
}
