import CUlm
import Foundation

/// Playback state from the C ABI.
public enum UlmPlayState: Int32, Sendable {
    case stopped = 0
    case playing = 1
    case paused = 2
}

/// Swift wrapper around one `UlmEngine`. The process owns a single instance.
public final class UlmEngineHandle: @unchecked Sendable {
    private var raw: OpaquePointer?

    public init(headless: Bool = false) {
        raw = headless ? ulm_engine_create_headless() : ulm_engine_create()
    }

    deinit {
        if let raw {
            ulm_engine_destroy(raw)
        }
    }

    public var isValid: Bool { raw != nil }

    public var lastError: String {
        guard let raw, let ptr = ulm_engine_last_error(raw) else { return "" }
        return String(cString: ptr)
    }

    @discardableResult
    public func loadFile(_ path: String) -> Bool {
        withCString(path) { ulm_engine_load_file(raw, $0) == 0 }
    }

    @discardableResult
    public func loadPlaylist(_ path: String) -> Bool {
        withCString(path) { ulm_engine_load_playlist(raw, $0) == 0 }
    }

    @discardableResult
    public func play() -> Bool { ulm_engine_play(raw) == 0 }

    @discardableResult
    public func pause() -> Bool { ulm_engine_pause(raw) == 0 }

    @discardableResult
    public func stop() -> Bool { ulm_engine_stop(raw) == 0 }

    @discardableResult
    public func seek(seconds: Double) -> Bool {
        ulm_engine_seek_secs(raw, seconds) == 0
    }

    @discardableResult
    public func next() -> Bool { ulm_engine_next(raw) == 0 }

    @discardableResult
    public func previous() -> Bool { ulm_engine_previous(raw) == 0 }

    public var state: UlmPlayState {
        UlmPlayState(rawValue: ulm_engine_state(raw)) ?? .stopped
    }

    public var positionSecs: Double { ulm_engine_position_secs(raw) }
    public var durationSecs: Double { ulm_engine_duration_secs(raw) }

    public var volume: Float {
        get { ulm_engine_volume(raw) }
        set { _ = ulm_engine_set_volume(raw, newValue) }
    }

    public var shuffle: Bool {
        get { ulm_engine_shuffle(raw) }
        set { _ = ulm_engine_set_shuffle(raw, newValue) }
    }

    public var repeatMode: RepeatCycle {
        get { RepeatCycle(rawValue: Int(ulm_engine_repeat(raw))) ?? .off }
        set { _ = ulm_engine_set_repeat(raw, Int32(newValue.rawValue)) }
    }

    @discardableResult
    public func cycleRepeat() -> RepeatCycle {
        RepeatCycle(rawValue: Int(ulm_engine_cycle_repeat(raw))) ?? .off
    }

    public var replayGain: Int32 {
        get { ulm_engine_replaygain(raw) }
        set { _ = ulm_engine_set_replaygain(raw, newValue) }
    }

    public var gapless: Bool {
        get { ulm_engine_gapless(raw) }
        set { _ = ulm_engine_set_gapless(raw, newValue) }
    }

    public var eqEnabled: Bool {
        get { ulm_engine_eq_enabled(raw) }
        set { _ = ulm_engine_set_eq_enabled(raw, newValue) }
    }

    public var preampDb: Float {
        get { ulm_engine_preamp_db(raw) }
        set { _ = ulm_engine_set_preamp_db(raw, newValue) }
    }

    public func eqBand(_ index: Int) -> Float {
        ulm_engine_eq_band(raw, UInt32(index))
    }

    public func setEqBand(_ index: Int, db: Float) {
        _ = ulm_engine_set_eq_band(raw, UInt32(index), db)
    }

    @discardableResult
    public func applyPreset(_ name: String) -> Bool {
        withCString(name) { ulm_engine_apply_preset(raw, $0) == 0 }
    }

    public var deviceActive: Bool { ulm_engine_device_active(raw) }
    public var sampleRate: UInt32 { ulm_engine_sample_rate(raw) }
    public var trackSampleRate: UInt32 { ulm_engine_track_sample_rate(raw) }
    public var trackChannels: UInt32 { ulm_engine_track_channels(raw) }

    public var title: String { copyString { ulm_engine_title(raw, $0, $1) } }
    public var artist: String { copyString { ulm_engine_artist(raw, $0, $1) } }
    public var codec: String { copyString { ulm_engine_codec(raw, $0, $1) } }
    public var path: String { copyString { ulm_engine_path(raw, $0, $1) } }

    public var playlistLength: Int { Int(ulm_engine_playlist_len(raw)) }
    public var playlistCurrent: Int { Int(ulm_engine_playlist_current(raw)) }

    public func playlistTitle(_ index: Int) -> String {
        copyString { ulm_engine_playlist_title(raw, UInt(index), $0, $1) }
    }

    public func playlistPath(_ index: Int) -> String {
        copyString { ulm_engine_playlist_path(raw, UInt(index), $0, $1) }
    }

    public func playlistDuration(_ index: Int) -> Double {
        ulm_engine_playlist_duration(raw, UInt(index))
    }

    @discardableResult
    public func playlistAdd(_ path: String) -> Bool {
        withCString(path) { ulm_engine_playlist_add(raw, $0) == 0 }
    }

    @discardableResult
    public func playlistRemove(_ index: Int) -> Bool {
        ulm_engine_playlist_remove(raw, UInt(index)) == 0
    }

    @discardableResult
    public func playlistClear() -> Bool {
        ulm_engine_playlist_clear(raw) == 0
    }

    @discardableResult
    public func playlistPlay(index: Int) -> Bool {
        ulm_engine_playlist_play_index(raw, UInt(index)) == 0
    }

    public func spectrum(bands: Int) -> [Float] {
        var out = [Float](repeating: 0, count: bands)
        let written = out.withUnsafeMutableBufferPointer { buf in
            ulm_engine_spectrum(raw, buf.baseAddress, UInt(bands))
        }
        return Array(out.prefix(Int(written)))
    }

    @discardableResult
    public func render(frames: Int) -> Int {
        var out = [Float](repeating: 0, count: frames * 2)
        return out.withUnsafeMutableBufferPointer { buf in
            Int(ulm_engine_render(raw, buf.baseAddress, UInt(frames)))
        }
    }

    public func oscilloscope(count: Int = 76) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        let written = out.withUnsafeMutableBufferPointer { buf in
            ulm_engine_oscilloscope(raw, buf.baseAddress, UInt(count))
        }
        return Array(out.prefix(Int(written)))
    }

    /// Left RMS, right RMS, left peak, right peak in `0...1`.
    public func vuLevels() -> [Float] {
        var out = [Float](repeating: 0, count: 4)
        let written = out.withUnsafeMutableBufferPointer { buf in
            ulm_engine_vu(raw, buf.baseAddress, 4)
        }
        return Array(out.prefix(Int(written)))
    }

    public func snapshotModel() -> TransportModel {
        var rows: [PlaylistRow] = []
        for i in 0..<playlistLength {
            let duration = playlistDuration(i)
            rows.append(
                PlaylistRow(
                    title: playlistTitle(i),
                    path: playlistPath(i),
                    durationSecs: duration >= 0 ? duration : nil
                )
            )
        }
        let current = playlistCurrent >= 0 ? playlistCurrent : nil
        let duration = durationSecs
        return TransportModel(
            rows: rows,
            currentIndex: current,
            selectedIndex: current,
            state: TransportState(rawValue: Int(state.rawValue)) ?? .stopped,
            shuffle: shuffle,
            repeatMode: repeatMode,
            volume: Double(volume),
            positionSecs: positionSecs,
            durationSecs: duration >= 0 ? duration : nil
        )
    }

    private func withCString<T>(_ string: String, _ body: (UnsafePointer<CChar>) -> T) -> T {
        string.withCString(body)
    }

    private func copyString(_ read: (UnsafeMutablePointer<CChar>, UInt) -> UInt) -> String {
        var buffer = [CChar](repeating: 0, count: 512)
        let written = buffer.withUnsafeMutableBufferPointer { ptr in
            read(ptr.baseAddress!, UInt(ptr.count))
        }
        if written == 0 {
            return ""
        }
        return String(cString: buffer)
    }
}

/// Standalone analyzer for companion PCM captured from Spotify or a browser.
public final class UlmAnalyzerHandle: @unchecked Sendable {
    private var raw: OpaquePointer?
    private let lock = NSLock()

    public init() {
        raw = ulm_analyzer_create()
    }

    deinit {
        if let raw {
            ulm_analyzer_destroy(raw)
        }
    }

    public var isValid: Bool { raw != nil }

    public func push(samples: [Float], channels: Int, sampleRate: Int) {
        guard channels > 0, !samples.isEmpty else { return }
        let frames = samples.count / channels
        guard frames > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        samples.withUnsafeBufferPointer { buf in
            ulm_analyzer_push(raw, buf.baseAddress, UInt(frames), UInt32(channels), UInt32(sampleRate))
        }
    }

    public func spectrum(bands: Int) -> [Float] {
        var out = [Float](repeating: 0, count: bands)
        lock.lock()
        defer { lock.unlock() }
        let written = out.withUnsafeMutableBufferPointer { buf in
            ulm_analyzer_spectrum(raw, buf.baseAddress, UInt(bands))
        }
        return Array(out.prefix(Int(written)))
    }

    public func oscilloscope(count: Int = 76) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        lock.lock()
        defer { lock.unlock() }
        let written = out.withUnsafeMutableBufferPointer { buf in
            ulm_analyzer_oscilloscope(raw, buf.baseAddress, UInt(count))
        }
        return Array(out.prefix(Int(written)))
    }

    /// Left RMS, right RMS, left peak, right peak in `0...1`.
    public func vuLevels() -> [Float] {
        var out = [Float](repeating: 0, count: 4)
        lock.lock()
        defer { lock.unlock() }
        let written = out.withUnsafeMutableBufferPointer { buf in
            ulm_analyzer_vu(raw, buf.baseAddress, 4)
        }
        return Array(out.prefix(Int(written)))
    }
}

/// Choose local engine bars or companion bars. Empty companion input stays silent.
public func visualizerBars(
    local: [Float],
    companion: [Float],
    useCompanion: Bool,
    bands: Int
) -> [Float] {
    let source = useCompanion ? companion : local
    if source.isEmpty {
        return [Float](repeating: 0, count: max(bands, 0))
    }
    return source
}

/// Loaded skin tokens and optional classic sprites.
public final class UlmSkinHandle: @unchecked Sendable {
    private var raw: OpaquePointer?

    public init?(path: String) {
        raw = path.withCString { ulm_skin_load($0) }
        if raw == nil {
            return nil
        }
    }

    deinit {
        if let raw {
            ulm_skin_destroy(raw)
        }
    }

    public var name: String {
        var buffer = [CChar](repeating: 0, count: 128)
        _ = buffer.withUnsafeMutableBufferPointer { ptr in
            ulm_skin_name(raw, ptr.baseAddress, UInt(ptr.count))
        }
        return String(cString: buffer)
    }

    public var isClassic: Bool { ulm_skin_kind(raw) == 1 }

    public func rgb(_ token: Int32) -> (UInt8, UInt8, UInt8) {
        var rgb: [UInt8] = [0, 0, 0]
        _ = rgb.withUnsafeMutableBufferPointer { ptr in
            ulm_skin_token_rgb(raw, token, ptr.baseAddress)
        }
        return (rgb[0], rgb[1], rgb[2])
    }

    public func visRGB(_ index: Int) -> (UInt8, UInt8, UInt8) {
        var rgb: [UInt8] = [0, 0, 0]
        _ = rgb.withUnsafeMutableBufferPointer { ptr in
            ulm_skin_vis_rgb(raw, UInt32(index), ptr.baseAddress)
        }
        return (rgb[0], rgb[1], rgb[2])
    }

    public func hasSprite(_ name: String) -> Bool {
        name.withCString { ulm_skin_has_sprite(raw, $0) }
    }

    public func spriteSize(_ name: String) -> (UInt32, UInt32) {
        name.withCString { cName in
            (ulm_skin_sprite_width(raw, cName), ulm_skin_sprite_height(raw, cName))
        }
    }

    public func spriteRGBA(_ name: String) -> [UInt8] {
        let size = spriteSize(name)
        let count = Int(size.0 * size.1 * 4)
        guard count > 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: count)
        _ = name.withCString { cName in
            bytes.withUnsafeMutableBufferPointer { ptr in
                ulm_skin_copy_sprite(raw, cName, ptr.baseAddress, UInt(count))
            }
        }
        return bytes
    }
}

/// Locate a bundled Ulm Studio skin from the repo, the app bundle, or cwd.
public func studioSkinPath(dark: Bool) -> String {
    let folder = dark ? "ulm-studio-dark" : "ulm-studio"
    var candidates: [String] = []
    if let resource = Bundle.main.resourceURL?.appendingPathComponent("skins/\(folder)").path {
        candidates.append(resource)
    }
    candidates.append(
        Bundle.main.bundleURL.deletingLastPathComponent()
            .appendingPathComponent("skins/\(folder)").path
    )
    candidates.append(FileManager.default.currentDirectoryPath + "/skins/\(folder)")
    candidates.append(FileManager.default.currentDirectoryPath + "/../skins/\(folder)")
    for path in candidates where FileManager.default.fileExists(atPath: path + "/skin.toml") {
        return path
    }
    return "skins/\(folder)"
}

/// Locate the bundled Ulm Studio bone skin from the repo, the app bundle, or cwd.
public func defaultStudioSkinPath() -> String {
    studioSkinPath(dark: false)
}
