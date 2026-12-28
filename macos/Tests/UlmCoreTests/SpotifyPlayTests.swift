import XCTest
@testable import UlmCore

final class SpotifyPlayTests: XCTestCase {
    private func item(_ title: String, uri: String) -> SpotifyQueueItem {
        SpotifyQueueItem(title: title, artist: "Mac Miller", durationSecs: 164, uri: uri)
    }

    func testListPlayKeepsPlaylistContextWithURIOffset() {
        let items = [
            item("Nikes on My Feet", uri: "spotify:track:aaa"),
            item("Dang!", uri: "spotify:track:bbb"),
        ]
        let request = spotifyListPlayRequest(
            contextURI: "spotify:playlist:pl1",
            items: items,
            index: 1
        )
        XCTAssertEqual(request?.contextURI, "spotify:playlist:pl1")
        XCTAssertEqual(request?.offsetURI, "spotify:track:bbb")
        XCTAssertNil(request?.offsetPosition)
        XCTAssertEqual(request?.uris, [])
        let body = request?.jsonObject ?? [:]
        XCTAssertEqual(body["context_uri"] as? String, "spotify:playlist:pl1")
        XCTAssertEqual((body["offset"] as? [String: String])?["uri"], "spotify:track:bbb")
        XCTAssertNil(body["uris"])
    }

    func testListPlayUsesPositionWhenURIIsAmbiguous() {
        let items = [
            item("Nikes on My Feet", uri: "spotify:track:aaa"),
            item("Intro", uri: "spotify:track:bbb"),
            item("Nikes on My Feet", uri: "spotify:track:aaa"),
        ]
        let request = spotifyListPlayRequest(
            contextURI: "spotify:album:alb1",
            items: items,
            index: 2
        )
        XCTAssertEqual(request?.offsetPosition, 2)
        XCTAssertNil(request?.offsetURI)
        let offset = request?.jsonObject["offset"] as? [String: Int]
        XCTAssertEqual(offset?["position"], 2)
    }

    func testListPlayWithoutContextSendsVisibleURIsFromClickedRow() {
        let items = (0..<5).map { item("Track \($0)", uri: "spotify:track:t\($0)") }
        let request = spotifyListPlayRequest(contextURI: "", items: items, index: 2)
        XCTAssertNil(request?.contextURI)
        XCTAssertEqual(
            request?.uris,
            ["spotify:track:t2", "spotify:track:t3", "spotify:track:t4"]
        )
        XCTAssertEqual(request?.jsonObject["uris"] as? [String], request?.uris)
    }

    func testListPlayCapsURIListAtAPILimit() {
        let items = (0..<140).map { item("Track \($0)", uri: "spotify:track:t\($0)") }
        let request = spotifyListPlayRequest(contextURI: "", items: items, index: 10)
        XCTAssertEqual(request?.uris.count, spotifyPlayURILimit)
        XCTAssertEqual(request?.uris.first, "spotify:track:t10")
        XCTAssertEqual(request?.uris.last, "spotify:track:t109")
    }

    func testArtistContextIsPlayable() {
        XCTAssertEqual(spotifyPlayableContextURI("spotify:artist:art1"), "spotify:artist:art1")
        XCTAssertNil(spotifyPlayableContextURI("spotify:track:aaa"))
        XCTAssertEqual(
            spotifyResolvedContextURI(playerURI: "", listURI: "spotify:playlist:pl1"),
            "spotify:playlist:pl1"
        )
        XCTAssertEqual(
            spotifyResolvedContextURI(
                playerURI: "spotify:album:alb1",
                listURI: "spotify:playlist:pl1"
            ),
            "spotify:album:alb1"
        )
    }

    func testQueueClickKeepsContextOrSkipsWithoutSingleURIPlay() {
        let contextItems = [
            item("Nikes on My Feet", uri: "spotify:track:aaa"),
            item("Dang!", uri: "spotify:track:bbb"),
            item("Weekend", uri: "spotify:track:ccc"),
        ]
        let queueRows = [
            item("Nikes on My Feet", uri: "spotify:track:aaa"),
            item("Dang!", uri: "spotify:track:bbb"),
            item("Queued", uri: "spotify:track:zzz"),
        ]
        XCTAssertEqual(
            spotifyQueueClick(
                contextURI: "spotify:playlist:pl1",
                contextItems: contextItems,
                queueRows: queueRows,
                index: 0
            ),
            .none
        )
        XCTAssertEqual(
            spotifyQueueClick(
                contextURI: "spotify:playlist:pl1",
                contextItems: contextItems,
                queueRows: queueRows,
                index: 1
            ),
            .play(
                SpotifyPlayRequest(
                    contextURI: "spotify:playlist:pl1",
                    offsetURI: "spotify:track:bbb"
                )
            )
        )
        XCTAssertEqual(
            spotifyQueueClick(
                contextURI: "spotify:playlist:pl1",
                contextItems: contextItems,
                queueRows: queueRows,
                index: 2
            ),
            .skip(2)
        )
        XCTAssertEqual(
            spotifyQueueClick(
                contextURI: "",
                contextItems: [],
                queueRows: queueRows,
                index: 1
            ),
            .play(
                SpotifyPlayRequest(uris: ["spotify:track:bbb", "spotify:track:zzz"])
            )
        )
    }

    func testKeepDisplayedListUntilReadableContextChanges() {
        let current = SpotifyContextList(
            contextURI: "spotify:playlist:pl1",
            name: "Swimming",
            items: [item("Nikes on My Feet", uri: "spotify:track:aaa")],
            total: 1
        )
        XCTAssertTrue(
            spotifyKeepDisplayedContextList(
                current: current,
                incomingContextURI: "",
                incomingListReady: false
            )
        )
        XCTAssertTrue(
            spotifyKeepDisplayedContextList(
                current: current,
                incomingContextURI: "spotify:playlist:pl1",
                incomingListReady: false
            )
        )
        XCTAssertTrue(
            spotifyKeepDisplayedContextList(
                current: current,
                incomingContextURI: "spotify:artist:art1",
                incomingListReady: false
            )
        )
        XCTAssertFalse(
            spotifyKeepDisplayedContextList(
                current: current,
                incomingContextURI: "spotify:playlist:pl1",
                incomingListReady: true
            )
        )
        XCTAssertFalse(
            spotifyKeepDisplayedContextList(
                current: current,
                incomingContextURI: "spotify:album:alb2",
                incomingListReady: true
            )
        )
        XCTAssertFalse(
            spotifyKeepDisplayedContextList(
                current: SpotifyContextList(),
                incomingContextURI: "",
                incomingListReady: false
            )
        )
    }

    func testCollapseQueuePaddingOfRepeatedCurrentTrack() {
        let current = item("Nikes on My Feet", uri: "spotify:track:aaa")
        let padded = SpotifyQueue(
            currentlyPlaying: current,
            upcoming: Array(repeating: current, count: 10)
        )
        let collapsed = collapseSpotifyQueuePadding(padded)
        XCTAssertEqual(collapsed.rows.count, 1)
        XCTAssertEqual(collapsed.currentlyPlaying?.title, "Nikes on My Feet")
        XCTAssertTrue(collapsed.upcoming.isEmpty)

        let mixed = SpotifyQueue(
            currentlyPlaying: current,
            upcoming: [
                item("Dang!", uri: "spotify:track:bbb"),
                current,
                current,
                current,
            ]
        )
        XCTAssertEqual(collapseSpotifyQueuePadding(mixed).upcoming.map(\.uri), ["spotify:track:bbb"])

        let genuine = SpotifyQueue(
            currentlyPlaying: current,
            upcoming: [item("Dang!", uri: "spotify:track:bbb"), current]
        )
        XCTAssertEqual(collapseSpotifyQueuePadding(genuine).upcoming.count, 2)
    }

    func testParseQueueJSONCollapsesPadding() {
        let json = """
        {
          "currently_playing": {
            "name": "Nikes on My Feet",
            "duration_ms": 164000,
            "uri": "spotify:track:aaa",
            "artists": [{ "name": "Mac Miller" }]
          },
          "queue": [
            {
              "name": "Nikes on My Feet",
              "duration_ms": 164000,
              "uri": "spotify:track:aaa",
              "artists": [{ "name": "Mac Miller" }]
            },
            {
              "name": "Nikes on My Feet",
              "duration_ms": 164000,
              "uri": "spotify:track:aaa",
              "artists": [{ "name": "Mac Miller" }]
            }
          ]
        }
        """.data(using: .utf8)!
        let queue = parseSpotifyQueueJSON(json)
        XCTAssertEqual(queue?.rows.count, 1)
        XCTAssertEqual(queue?.currentlyPlaying?.displayTitle, "Nikes on My Feet — Mac Miller")
    }
}
