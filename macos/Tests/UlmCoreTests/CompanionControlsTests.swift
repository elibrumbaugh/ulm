import XCTest
@testable import UlmCore

final class CompanionControlsTests: XCTestCase {
    func testLocalMatrixEnablesEngineControlsAndDisablesLike() {
        let matrix = companionControlMatrix(
            showingCompanion: false,
            source: nil,
            spotifyWebAPIReady: false,
            spotifyAppleScriptAvailable: false,
            youtubeBridgeConnected: false,
            youtubeJavaScriptAvailable: false,
            likeEnabled: false,
            seekEnabled: true,
            volumeEnabled: true
        )
        XCTAssertEqual(matrix.source, .local)
        XCTAssertTrue(matrix.shuffle.enabled)
        XCTAssertTrue(matrix.repeat.enabled)
        XCTAssertTrue(matrix.equalizer.enabled)
        XCTAssertTrue(matrix.playlistAdd.enabled)
        XCTAssertTrue(matrix.playlistRemove.enabled)
        XCTAssertTrue(matrix.playlistClear.enabled)
        XCTAssertTrue(matrix.stop.enabled)
        XCTAssertTrue(matrix.visualizer.enabled)
        XCTAssertFalse(matrix.like.enabled)
        XCTAssertNil(matrix.equalizer.tooltip)
    }

    func testSpotifyMatrixDisablesEqAndPlaylistEdits() {
        let matrix = companionControlMatrix(
            showingCompanion: true,
            source: .spotify,
            spotifyWebAPIReady: true,
            spotifyAppleScriptAvailable: true,
            youtubeBridgeConnected: false,
            youtubeJavaScriptAvailable: false,
            likeEnabled: true,
            seekEnabled: true,
            volumeEnabled: true
        )
        XCTAssertEqual(matrix.source, .spotify)
        XCTAssertTrue(matrix.shuffle.enabled)
        XCTAssertTrue(matrix.repeat.enabled)
        XCTAssertFalse(matrix.equalizer.enabled)
        XCTAssertEqual(matrix.equalizer.tooltip, companionEqTooltip)
        XCTAssertFalse(matrix.playlistAdd.enabled)
        XCTAssertFalse(matrix.playlistRemove.enabled)
        XCTAssertFalse(matrix.playlistClear.enabled)
        XCTAssertEqual(matrix.playlistAdd.tooltip, companionPlaylistEditTooltip)
        XCTAssertEqual(
            companionPlaylistEditTooltip,
            "Playlist editing is for local files; YouTube Music/Spotify lists are read-only."
        )
        XCTAssertTrue(matrix.stop.enabled)
        XCTAssertTrue(matrix.visualizer.enabled)
        XCTAssertTrue(matrix.like.enabled)
        XCTAssertTrue(matrix.seek.enabled)
        XCTAssertTrue(matrix.volume.enabled)
    }

    func testYouTubeBridgeEnablesShuffleAndRepeat() {
        let matrix = companionControlMatrix(
            showingCompanion: true,
            source: .youtubeMusic,
            spotifyWebAPIReady: false,
            spotifyAppleScriptAvailable: false,
            youtubeBridgeConnected: true,
            youtubeJavaScriptAvailable: true,
            likeEnabled: true,
            seekEnabled: true,
            volumeEnabled: true
        )
        XCTAssertEqual(matrix.source, .youtubeMusic)
        XCTAssertTrue(matrix.shuffle.enabled)
        XCTAssertTrue(matrix.repeat.enabled)
        XCTAssertFalse(matrix.equalizer.enabled)
        XCTAssertFalse(matrix.playlistClear.enabled)
        XCTAssertTrue(matrix.like.enabled)
    }

    func testYouTubeWithoutBridgeOrJavaScriptDisablesShuffle() {
        let matrix = companionControlMatrix(
            showingCompanion: true,
            source: .youtubeMusic,
            spotifyWebAPIReady: false,
            spotifyAppleScriptAvailable: false,
            youtubeBridgeConnected: false,
            youtubeJavaScriptAvailable: false,
            likeEnabled: false,
            seekEnabled: false,
            volumeEnabled: false
        )
        XCTAssertFalse(matrix.shuffle.enabled)
        XCTAssertFalse(matrix.repeat.enabled)
        XCTAssertEqual(matrix.shuffle.tooltip, companionShuffleUnavailableTooltip)
        XCTAssertFalse(matrix.seek.enabled)
        XCTAssertFalse(matrix.volume.enabled)
        XCTAssertFalse(matrix.like.enabled)
        XCTAssertTrue(matrix.stop.enabled)
        XCTAssertTrue(matrix.visualizer.enabled)
    }

    func testSpotifyRepeatAndShuffleParsing() {
        XCTAssertEqual(CompanionRepeatMode.fromSpotify("off"), .off)
        XCTAssertEqual(CompanionRepeatMode.fromSpotify("context"), .all)
        XCTAssertEqual(CompanionRepeatMode.fromSpotify("track"), .one)
        XCTAssertEqual(CompanionRepeatMode.fromSpotify("true"), .all)
        XCTAssertEqual(CompanionRepeatMode.off.cycled(), .all)
        XCTAssertEqual(CompanionRepeatMode.all.cycled(), .one)
        XCTAssertEqual(CompanionRepeatMode.one.cycled(), .off)
        XCTAssertEqual(CompanionRepeatMode.one.spotifyAPIValue, "track")

        let player = """
        {
          "shuffle_state": true,
          "repeat_state": "track",
          "context": { "type": "album", "uri": "spotify:album:alb1" },
          "item": { "uri": "spotify:track:abc", "name": "Nude" }
        }
        """.data(using: .utf8)!
        let context = parseSpotifyPlayerJSON(player)
        XCTAssertEqual(context?.shuffle, true)
        XCTAssertEqual(context?.repeatMode, .one)

        let track = parseSpotifyOutput("playing|Nude|Radiohead|234000|12.5|64|true|false")
        XCTAssertEqual(track?.shuffle, true)
        XCTAssertEqual(track?.repeatMode, .off)
    }

    func testYtmShuffleRepeatRoundTripAndTitleSanitizer() {
        var state = YtmBridgeState(title: "Nude", artist: "Radiohead", playlistTitle: "AUTOPLAY IS ON")
        state.shuffle = true
        state.repeatMode = .one
        let decoded = decodeYtmBridgeState(encodeYtmBridgeState(state)!)
        XCTAssertEqual(decoded?.shuffle, true)
        XCTAssertEqual(decoded?.repeatMode, .one)
        XCTAssertEqual(decoded?.asExternalTrack?.shuffle, true)
        XCTAssertEqual(sanitizedCompanionListTitle("AUTOPLAY IS ON", fallback: "YTM LIST"), "YTM LIST")
        XCTAssertEqual(sanitizedCompanionListTitle("In Rainbows", fallback: "YTM LIST"), "In Rainbows")
        XCTAssertEqual(companionPlaylistTotalLabel([255, 318, nil]), "09:33")
        XCTAssertNil(companionPlaylistTotalLabel([nil, nil]))
        XCTAssertEqual(companionPlaylistTotalSecs([10, nil, 5]), 15)
    }

    func testYtmBridgeFolderCandidatesPreferTheBundle() {
        let paths = ytmBridgeFolderCandidates(
            bundleResourcePath: "/App/Ulm.app/Contents/Resources",
            bundleParentPath: "/App",
            currentDirectory: "/repo"
        )
        XCTAssertEqual(paths.first, "/App/Ulm.app/Contents/Resources/extensions/ytm-bridge")
        XCTAssertTrue(paths.contains("/repo/extensions/ytm-bridge"))
    }
}
