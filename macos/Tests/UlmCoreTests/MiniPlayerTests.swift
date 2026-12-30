import XCTest
@testable import UlmCore

final class MiniPlayerTests: XCTestCase {
    func testDefaultStateIsTileMediumAlwaysOnTop() {
        let state = MiniPlayerState.default
        XCTAssertFalse(state.active)
        XCTAssertEqual(state.layout, .tile)
        XCTAssertEqual(state.size, .medium)
        XCTAssertTrue(state.alwaysOnTop)
        XCTAssertFalse(state.allSpaces)
        XCTAssertNil(state.originX)
    }

    func testLayoutAndSizeStateMachinePreservesTheOtherAxis() {
        var state = MiniPlayerState.default
        state = miniApplyingLayout(state, layout: .deck)
        XCTAssertEqual(state.layout, .deck)
        XCTAssertEqual(state.size, .medium)
        state = miniApplyingSize(state, size: .large)
        XCTAssertEqual(state.layout, .deck)
        XCTAssertEqual(state.size, .large)
        state = miniApplyingLayout(state, layout: .strip)
        XCTAssertEqual(state.size, .large)
        XCTAssertEqual(MiniSize.small.next, .medium)
        XCTAssertEqual(MiniSize.large.next, .small)
    }

    func testEnterAndLeaveKeepLayoutSizeAndPosition() {
        var state = MiniPlayerState(
            layout: .strip,
            size: .small,
            originX: 40,
            originY: 80,
            alwaysOnTop: false
        )
        state = miniEntering(state, firstUse: false)
        XCTAssertTrue(state.active)
        XCTAssertFalse(state.alwaysOnTop)
        state = miniLeaving(state)
        XCTAssertFalse(state.active)
        XCTAssertEqual(state.layout, .strip)
        XCTAssertEqual(state.size, .small)
        XCTAssertEqual(state.originX, 40)
        XCTAssertEqual(state.originY, 80)
    }

    func testFirstEnterDefaultsAlwaysOnTop() {
        let entered = miniEntering(MiniPlayerState(alwaysOnTop: false), firstUse: true)
        XCTAssertTrue(entered.active)
        XCTAssertTrue(entered.alwaysOnTop)
    }

    func testPersistenceRoundTrip() {
        let state = MiniPlayerState(
            active: true,
            layout: .deck,
            size: .small,
            originX: 120.5,
            originY: 64,
            alwaysOnTop: false,
            allSpaces: true
        )
        let encoded = miniEncodeDefaults(state)
        let decoded = miniDecodeDefaults(encoded)
        XCTAssertEqual(decoded, state)
    }

    func testDecodeMissingKeysUsesDefaultsAndUnsetAlwaysOnTop() {
        let decoded = miniDecodeDefaults([:])
        XCTAssertEqual(decoded.layout, .tile)
        XCTAssertEqual(decoded.size, .medium)
        XCTAssertTrue(decoded.alwaysOnTop)
        XCTAssertTrue(miniAlwaysOnTopIsUnset([:]))
        XCTAssertFalse(miniAlwaysOnTopIsUnset([MiniDefaultsKey.alwaysOnTop: false]))
    }

    func testWindowSizesMatchTheThreeLayouts() {
        XCTAssertEqual(miniWindowSize(layout: .tile, size: .small).width, 96)
        XCTAssertEqual(miniWindowSize(layout: .tile, size: .medium).width, 160)
        XCTAssertEqual(miniWindowSize(layout: .tile, size: .large).width, 240)
        XCTAssertEqual(miniWindowSize(layout: .deck, size: .small).height, 159)
        XCTAssertEqual(miniWindowSize(layout: .deck, size: .medium).height, 241)
        XCTAssertEqual(miniWindowSize(layout: .deck, size: .large).height, 327)
        XCTAssertEqual(miniWindowSize(layout: .strip, size: .small).height, 28)
        XCTAssertEqual(miniArtRect(layout: .strip, size: .large).width, 56)
        XCTAssertEqual(miniArtPixelSide(layout: .tile, size: .medium, backingScale: 2), 320)
    }

    func testSpotifyPicksCoveringThenLargestImage() {
        let images = [
            SpotifyAlbumImage(url: "https://i.scdn.co/image/small", width: 64, height: 64),
            SpotifyAlbumImage(url: "https://i.scdn.co/image/mid", width: 300, height: 300),
            SpotifyAlbumImage(url: "https://i.scdn.co/image/large", width: 640, height: 640),
        ]
        XCTAssertEqual(spotifyPickAlbumImage(images, neededSide: 160)?.url, "https://i.scdn.co/image/mid")
        XCTAssertEqual(spotifyPickAlbumImage(images, neededSide: 320)?.url, "https://i.scdn.co/image/large")
        XCTAssertEqual(spotifyPickAlbumImage(images, neededSide: 900)?.url, "https://i.scdn.co/image/large")
        XCTAssertNil(spotifyPickAlbumImage([], neededSide: 96))
    }

    func testParseSpotifyPlayerAlbumImages() {
        let player = """
        {
          "item": {
            "uri": "spotify:track:abc",
            "name": "Nude",
            "album": {
              "images": [
                { "url": "https://i.scdn.co/image/large", "width": 640, "height": 640 },
                { "url": "https://i.scdn.co/image/small", "width": 64, "height": 64 }
              ]
            }
          }
        }
        """.data(using: .utf8)!
        let context = parseSpotifyPlayerJSON(player)
        XCTAssertEqual(context?.albumImages.count, 2)
        XCTAssertEqual(spotifyPickAlbumImage(context?.albumImages ?? [], neededSide: 96)?.width, 640)
    }

    func testYtmThumbnailPrefersHighRes() {
        XCTAssertEqual(
            ytmHighResThumbnail("https://i.ytimg.com/vi/dQw4w9wg/hqdefault.jpg"),
            "https://i.ytimg.com/vi/dQw4w9wg/maxresdefault.jpg"
        )
        XCTAssertEqual(
            ytmHighResThumbnail("", videoId: "dQw4w9wg"),
            "https://i.ytimg.com/vi/dQw4w9wg/maxresdefault.jpg"
        )
        XCTAssertEqual(
            ytmUpgradeThumbnailURL("https://lh3.googleusercontent.com/abc=w60-h60-l90-rj"),
            "https://lh3.googleusercontent.com/abc=w720-h720-l90-rj"
        )
    }

    func testYtmBridgeRoundTripKeepsThumbnail() {
        var state = YtmBridgeState(title: "Nude", artist: "Radiohead")
        state.thumbnailURL = "https://i.ytimg.com/vi/abc12345/hqdefault.jpg"
        let decoded = decodeYtmBridgeState(encodeYtmBridgeState(state)!)
        XCTAssertEqual(decoded?.thumbnailURL, "https://i.ytimg.com/vi/abc12345/maxresdefault.jpg")
        XCTAssertEqual(decoded?.asExternalTrack?.artworkURL, "https://i.ytimg.com/vi/abc12345/maxresdefault.jpg")
    }

    func testHoverDurationRespectsReduceMotion() {
        XCTAssertEqual(miniHoverDuration(reduceMotion: false), 0.18, accuracy: 0.001)
        XCTAssertEqual(miniHoverDuration(reduceMotion: true), 0)
    }

    func testDeckStripKeepsTitleKeysAndProgressApart() {
        for size in MiniSize.allCases {
            let layout = miniDeckLayout(size: size)
            XCTAssertFalse(miniRectsOverlap(layout.previous, layout.play))
            XCTAssertFalse(miniRectsOverlap(layout.play, layout.next))
            XCTAssertFalse(miniRectsOverlap(layout.previous, layout.progress))
            XCTAssertFalse(miniRectsOverlap(layout.play, layout.progress))
            if let title = layout.title {
                XCTAssertFalse(miniRectsOverlap(title, layout.previous))
                XCTAssertFalse(miniRectsOverlap(title, layout.play))
                XCTAssertFalse(miniRectsOverlap(title, layout.next))
                XCTAssertFalse(miniRectsOverlap(title, layout.progress))
                XCTAssertLessThanOrEqual(title.maxY, layout.previous.y)
            }
            if let artist = layout.artist {
                XCTAssertFalse(miniRectsOverlap(artist, layout.play))
                XCTAssertLessThanOrEqual(artist.maxY, layout.previous.y)
                XCTAssertLessThanOrEqual(layout.previous.y - artist.maxY, 8)
            } else if let title = layout.title {
                XCTAssertLessThanOrEqual(layout.previous.y - title.maxY, 8)
            }
            XCTAssertEqual(layout.previous.x, layout.title?.x)
            XCTAssertEqual(layout.progress.x, layout.title?.x)
            XCTAssertEqual(layout.progress.maxX, layout.strip.maxX - 8)
            XCTAssertEqual(layout.progress.y - layout.previous.maxY, 8)
            XCTAssertEqual(miniCornerRadius(size: size), size == .small ? 6 : (size == .medium ? 7 : 8))

            let strip = miniStripLayout(size: size)
            XCTAssertEqual(strip.progress.x, strip.textX)
            XCTAssertEqual(strip.progress.maxX, strip.previous.x - 8, accuracy: 0.001)
            XCTAssertEqual(strip.progress.width, strip.textWidth)
        }
        XCTAssertNil(miniDeckLayout(size: .small).artist)
        XCTAssertNotNil(miniDeckLayout(size: .medium).artist)
    }

    func testSnapMiniWindowToScreenEdge() {
        let moving = LogicalRect(x: 6, y: 40, width: 160, height: 160)
        let screen = LogicalRect(x: 0, y: 0, width: 1440, height: 900)
        let snapped = snapRect(moving, to: [], screen: screen, threshold: 10)
        XCTAssertEqual(snapped.x, 0, accuracy: 0.001)
        XCTAssertEqual(snapped.y, 40, accuracy: 0.001)
    }
}
