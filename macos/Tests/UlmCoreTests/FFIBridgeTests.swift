import XCTest
@testable import UlmCore

final class FFIBridgeTests: XCTestCase {
    func testHeadlessEngineRoundTrip() throws {
        let engine = UlmEngineHandle(headless: true)
        XCTAssertTrue(engine.isValid)
        engine.volume = 0.35
        XCTAssertEqual(engine.volume, 0.35, accuracy: 0.001)
        engine.eqEnabled = true
        engine.setEqBand(0, db: 4)
        XCTAssertEqual(engine.eqBand(0), 4, accuracy: 0.05)
        engine.replayGain = 1
        XCTAssertEqual(engine.replayGain, 1)
        engine.gapless = false
        XCTAssertFalse(engine.gapless)
        engine.shuffle = true
        XCTAssertTrue(engine.shuffle)
        XCTAssertEqual(engine.cycleRepeat(), .all)

        let wav = try writeTone()
        XCTAssertTrue(engine.loadFile(wav.path))
        XCTAssertTrue(engine.play())
        XCTAssertEqual(engine.state, .playing)
        XCTAssertFalse(engine.title.isEmpty)
        XCTAssertEqual(engine.playlistLength, 1)
        XCTAssertGreaterThan(engine.playlistDuration(0), 0)
        XCTAssertGreaterThan(engine.spectrum(bands: 8).count, 0)
        XCTAssertTrue(engine.stop())
        XCTAssertEqual(engine.state, .stopped)
        try? FileManager.default.removeItem(at: wav)
    }

    func testStudioSkinTokens() {
        let path = defaultStudioSkinPath()
        let skin = UlmSkinHandle(path: path)
        XCTAssertNotNil(skin)
        XCTAssertEqual(skin?.name, "Ulm Studio")
        XCTAssertEqual(skin?.isClassic, false)
        let dark = UlmSkinHandle(path: studioSkinPath(dark: true))
        XCTAssertEqual(dark?.name, "Ulm Studio (Charcoal)")
        let accent = skin?.rgb(5)
        XCTAssertEqual(accent?.0, 0xD9)
        XCTAssertEqual(accent?.1, 0x4E)
        XCTAssertEqual(accent?.2, 0x1F)
        let title = skin?.rgb(8)
        XCTAssertEqual(title?.0, 0x1A)
        XCTAssertEqual(title?.1, 0x1A)
        XCTAssertEqual(title?.2, 0x18)
        let well = skin?.rgb(10)
        XCTAssertEqual(well?.0, 0xEA)
        XCTAssertEqual(well?.1, 0xE6)
        XCTAssertEqual(well?.2, 0xDC)
        let selected = skin?.rgb(11)
        XCTAssertEqual(selected?.0, 0xDC)
        XCTAssertEqual(selected?.1, 0xD7)
        XCTAssertEqual(selected?.2, 0xCB)
        let darkWell = dark?.rgb(10)
        XCTAssertEqual(darkWell?.0, 0x0C)
        XCTAssertEqual(darkWell?.1, 0x0C)
        XCTAssertEqual(darkWell?.2, 0x0B)
        let darkTitle = dark?.rgb(8)
        XCTAssertEqual(darkTitle?.0, 0x9E)
        XCTAssertEqual(darkTitle?.1, 0x9A)
        XCTAssertEqual(darkTitle?.2, 0x92)
    }

    private func writeTone() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ulm-swift-\(UUID().uuidString).wav")
        let sampleRate: Int32 = 22050
        let frames = 2205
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
            let sample = Int16(sin(Double(i) * 2 * Double.pi * 440 / Double(sampleRate)) * 16000)
            append16(sample)
        }
        try data.write(to: url)
        return url
    }
}
