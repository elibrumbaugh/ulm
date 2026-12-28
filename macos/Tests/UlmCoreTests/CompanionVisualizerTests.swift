import XCTest
@testable import UlmCore

final class CompanionVisualizerTests: XCTestCase {
    func testAnalyzerPushProducesBarsAndScope() {
        let analyzer = UlmAnalyzerHandle()
        XCTAssertTrue(analyzer.isValid)
        var pcm = [Float](repeating: 0, count: 1024)
        for i in 0..<512 {
            let sample = sin(Float(i) * 0.2) * 0.8
            pcm[i * 2] = sample
            pcm[i * 2 + 1] = sample
        }
        analyzer.push(samples: pcm, channels: 2, sampleRate: 48_000)
        let bars = analyzer.spectrum(bands: 8)
        XCTAssertEqual(bars.count, 8)
        XCTAssertTrue(bars.contains(where: { $0 > 0.01 }))
        XCTAssertEqual(analyzer.oscilloscope(count: 16).count, 16)
        let vu = analyzer.vuLevels()
        XCTAssertEqual(vu.count, 4)
        XCTAssertTrue(vu[0] > 0.01)
    }

    func testVisualizerFallsBackWhenCompanionBarsAreEmpty() {
        let local: [Float] = [0.2, 0.4, 0.1]
        XCTAssertEqual(
            visualizerBars(local: local, companion: [], useCompanion: false, bands: 3),
            local
        )
        XCTAssertEqual(
            visualizerBars(local: local, companion: [0.9, 0.8], useCompanion: true, bands: 2),
            [0.9, 0.8]
        )
        XCTAssertEqual(
            visualizerBars(local: local, companion: [], useCompanion: true, bands: 4),
            [0, 0, 0, 0]
        )
    }
}
