import AppKit
import SwiftUI
import UlmCore

enum Snapshot {
    static func captureAll(controller: PlayerController, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        controller.scale = .one
        seedDemo(controller)

        let main = MainPlayerView(controller: controller)
        try write(view: main, size: NSSize(width: 275, height: 116), to: directory.appendingPathComponent("main.png"))

        controller.mainShaded = true
        try write(view: main, size: NSSize(width: 275, height: 14), to: directory.appendingPathComponent("main-shade.png"))
        controller.mainShaded = false

        let eq = EqualizerView(controller: controller)
        try write(view: eq, size: NSSize(width: 275, height: 116), to: directory.appendingPathComponent("eq.png"))

        let playlist = PlaylistView(controller: controller)
        try write(
            view: playlist,
            size: NSSize(width: 275, height: 116),
            to: directory.appendingPathComponent("playlist.png")
        )

        controller.scale = .two
        try write(view: main, size: NSSize(width: 550, height: 232), to: directory.appendingPathComponent("main-2x.png"))
        controller.mainShaded = true
        try write(view: main, size: NSSize(width: 550, height: 28), to: directory.appendingPathComponent("main-shade-2x.png"))
        controller.mainShaded = false
        try write(view: eq, size: NSSize(width: 550, height: 232), to: directory.appendingPathComponent("eq-2x.png"))
        try write(
            view: playlist,
            size: NSSize(width: 550, height: 232),
            to: directory.appendingPathComponent("playlist-2x.png")
        )
        controller.scale = .one

        let settings = SettingsModel(player: controller)
        let host = NSHostingView(rootView: SettingsView(model: settings))
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 560)
        try write(view: host, size: host.frame.size, to: directory.appendingPathComponent("settings.png"))
    }

    private static func seedDemo(_ controller: PlayerController) {
        if controller.engine.playlistLength == 0 {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("ulm-snap-\(ProcessInfo.processInfo.processIdentifier)")
            try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            let titles = ["study-no-4", "grid-and-measure", "warm-grey", "ten-bands", "shade-mode"]
            for (i, name) in titles.enumerated() {
                let url = tmp.appendingPathComponent("\(name).wav")
                try? writeTone(url, frequency: 220 + Double(i) * 110)
                _ = controller.engine.playlistAdd(url.path)
            }
            _ = controller.engine.playlistPlay(index: 0)
            _ = controller.engine.render(frames: 4096)
            _ = controller.engine.seek(seconds: 1.2)
        }
        _ = controller.engine.applyPreset("Rock")
        controller.engine.volume = 0.78
        controller.selectedPlaylistIndex = 0
    }

    static func write(view: NSView, size: NSSize, to url: URL) throws {
        view.frame = NSRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw SnapshotError.captureFailed
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw SnapshotError.captureFailed
        }
        try data.write(to: url)
    }
}

enum SnapshotError: Error {
    case captureFailed
}

private func writeTone(_ url: URL, frequency: Double) throws {
    let sampleRate: Int32 = 22050
    let frames = 22050 * 12
    var data = Data()
    func append32(_ value: Int32) {
        var v = value.littleEndian
        data.append(Data(bytes: &v, count: 4))
    }
    func append16(_ value: Int16) {
        var v = value.littleEndian
        data.append(Data(bytes: &v, count: 2))
    }
    data.append(contentsOf: Array("RIFF".utf8))
    append32(Int32(36 + frames * 2))
    data.append(contentsOf: Array("WAVE".utf8))
    data.append(contentsOf: Array("fmt ".utf8))
    append32(16)
    append16(1)
    append16(1)
    append32(sampleRate)
    append32(sampleRate * 2)
    append16(2)
    append16(16)
    data.append(contentsOf: Array("data".utf8))
    append32(Int32(frames * 2))
    for i in 0..<frames {
        let sample = Int16(sin(Double(i) * 2 * Double.pi * frequency / Double(sampleRate)) * 12000)
        append16(sample)
    }
    try data.write(to: url)
}
