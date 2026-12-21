import XCTest
@testable import UlmCore

final class ExternalNowPlayingTests: XCTestCase {
    func testLocalPlaybackWinsOverExternal() {
        let spotify = ExternalTrack(source: .spotify, title: "Nude", artist: "Radiohead", playing: true)
        XCTAssertEqual(
            companionOwner(localState: .playing, followEnabled: true, external: spotify),
            .local
        )
        XCTAssertEqual(
            companionOwner(localState: .paused, followEnabled: true, external: spotify),
            .local
        )
        XCTAssertEqual(
            companionOwner(localState: .stopped, followEnabled: true, external: spotify),
            .external
        )
        XCTAssertEqual(
            companionOwner(localState: .stopped, followEnabled: false, external: spotify),
            .local
        )
        XCTAssertEqual(
            companionOwner(localState: .stopped, followEnabled: true, external: nil),
            .local
        )
    }

    func testParseSpotifyPipeAndLabelledOutput() {
        let pipe = parseSpotifyOutput("playing|Nude|Radiohead|234000|12.5")
        XCTAssertEqual(pipe?.title, "Nude")
        XCTAssertEqual(pipe?.artist, "Radiohead")
        XCTAssertEqual(pipe?.durationSecs ?? 0, 234, accuracy: 0.01)
        XCTAssertEqual(pipe?.positionSecs ?? 0, 12.5, accuracy: 0.01)
        XCTAssertEqual(pipe?.playing, true)
        XCTAssertEqual(pipe?.sourceLine, "SPOTIFY · Radiohead")

        let labelled = parseSpotifyOutput(
            """
            state=paused
            name=Weird Fishes
            artist=Radiohead
            duration=318000
            position=4
            """
        )
        XCTAssertEqual(labelled?.title, "Weird Fishes")
        XCTAssertEqual(labelled?.playing, false)
        XCTAssertEqual(labelled?.durationSecs ?? 0, 318, accuracy: 0.01)
        XCTAssertNil(parseSpotifyOutput(""))
    }

    func testParseYouTubeMusicTabTitles() {
        let dashed = parseYouTubeMusicTitle("Nude - Radiohead - YouTube Music")
        XCTAssertEqual(dashed?.title, "Nude")
        XCTAssertEqual(dashed?.artist, "Radiohead")

        let piped = parseYouTubeMusicTitle("Weird Fishes | Radiohead | YouTube Music")
        XCTAssertEqual(piped?.title, "Weird Fishes")
        XCTAssertEqual(piped?.artist, "Radiohead")

        XCTAssertNil(parseYouTubeMusicTitle("YouTube Music"))
        XCTAssertEqual(parseYouTubeMusicTitle("Solo Title")?.title, "Solo Title")
    }

    func testPermissionDenialBackoffDoesNotRetry() {
        var gate = PermissionBackoff()
        XCTAssertFalse(gate.isDenied("spotify"))
        XCTAssertTrue(isAutomationDenied(-1743))
        XCTAssertTrue(isAutomationDenied(-10004))
        XCTAssertFalse(isAutomationDenied(-600))
        gate.recordDenial("spotify")
        XCTAssertTrue(gate.isDenied("spotify"))
        XCTAssertFalse(gate.isDenied("chrome"))
        XCTAssertNotNil(gate.settingsNote)
        gate.recordDenial("spotify")
        XCTAssertEqual(gate.denied, ["spotify"])
    }
}
