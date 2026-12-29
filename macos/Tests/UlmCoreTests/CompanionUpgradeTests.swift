import XCTest
@testable import UlmCore

final class CompanionUpgradeTests: XCTestCase {
    func testFuzzyFilterPrefersPrefixAndKeepsOrderOnEmptyQuery() {
        let titles = ["Nude", "Weird Fishes", "All I Need", "Reckoner", "House of Cards"]
        XCTAssertEqual(fuzzyFilterPlaylist(query: "", titles: titles).map(\.title), titles)
        let nude = fuzzyFilterPlaylist(query: "nu", titles: titles)
        XCTAssertEqual(nude.first?.title, "Nude")
        let fishes = fuzzyFilterPlaylist(query: "wfsh", titles: titles)
        XCTAssertEqual(fishes.first?.title, "Weird Fishes")
        XCTAssertTrue(fuzzyFilterPlaylist(query: "zzzz", titles: titles).isEmpty)
        let artist = fuzzyFilterPlaylist(
            query: "radio",
            titles: ["Nude", "Karma Police"],
            subtitles: ["Radiohead", "Radiohead"]
        )
        XCTAssertEqual(artist.count, 2)
    }

    func testParseSpotifySearchJSON() {
        let json = """
        {
          "tracks": {
            "items": [
              {
                "name": "Nude",
                "duration_ms": 255000,
                "uri": "spotify:track:abc",
                "artists": [{ "name": "Radiohead" }]
              },
              {
                "name": "Weird Fishes",
                "duration_ms": 318000,
                "uri": "spotify:track:def",
                "artists": [{ "name": "Radiohead" }]
              }
            ]
          }
        }
        """.data(using: .utf8)!
        let hits = parseSpotifySearchJSON(json)
        XCTAssertEqual(hits.count, 2)
        XCTAssertEqual(hits[0].title, "Nude")
        XCTAssertEqual(hits[0].uri, "spotify:track:abc")
        XCTAssertEqual(hits[0].durationSecs ?? 0, 255, accuracy: 0.01)
        XCTAssertEqual(hits[1].displayTitle, "Weird Fishes — Radiohead")
        XCTAssertTrue(parseSpotifySearchJSON(Data("{}".utf8)).isEmpty)
        XCTAssertEqual(spotifyTrackID(from: "spotify:track:abc"), "abc")
        XCTAssertNil(spotifyTrackID(from: "spotify:album:abc"))
    }

    func testSpotifyScopesNeedReconnect() {
        XCTAssertFalse(spotifyScopesNeedReconnect(nil))
        XCTAssertFalse(spotifyScopesNeedReconnect(""))
        XCTAssertTrue(
            spotifyScopesNeedReconnect("user-read-playback-state user-read-currently-playing")
        )
        XCTAssertFalse(spotifyScopesNeedReconnect(spotifyOAuthScopes))
        let url = spotifyAuthorizeURL(clientID: "abc123", challenge: "chal", state: "xyz")
        let text = url?.absoluteString ?? ""
        XCTAssertTrue(text.contains("user-modify-playback-state"))
        XCTAssertTrue(text.contains("user-library-read"))
        XCTAssertTrue(text.contains("user-library-modify"))
        XCTAssertTrue(text.contains("playlist-read-private"))
        XCTAssertTrue(text.contains("playlist-read-collaborative"))
    }

    func testYtmBridgeRoundTrip() {
        let state = YtmBridgeState(
            title: "Nude",
            artist: "Radiohead",
            album: "In Rainbows",
            durationSecs: 255,
            elapsedSecs: 12.5,
            playing: true,
            volume: 0.8,
            liked: true,
            queue: [
                YtmQueueItem(title: "Nude", artist: "Radiohead", durationSecs: 255, videoId: "aaa"),
                YtmQueueItem(title: "Weird Fishes", artist: "Radiohead", durationSecs: 318, videoId: "bbb"),
            ]
        )
        let encoded = encodeYtmBridgeState(state)
        XCTAssertNotNil(encoded)
        let decoded = decodeYtmBridgeState(encoded!)
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded?.asExternalTrack?.title, "Nude")
        XCTAssertEqual(decoded?.queue.count, 2)

        let command = YtmBridgeCommand(action: "playQueue", index: 1, position: 4.0, volume: 0.5)
        let commandData = encodeYtmBridgeCommand(command)
        XCTAssertEqual(decodeYtmBridgeCommand(commandData!), command)
        XCTAssertNil(decodeYtmBridgeState(Data("{\"type\":\"command\",\"action\":\"next\"}".utf8)))
        XCTAssertNil(decodeYtmBridgeCommand(Data("{\"type\":\"state\",\"title\":\"Nude\"}".utf8)))
    }

    func testVuMeterRMSAndBallistics() {
        XCTAssertEqual(vuRMS([]), 0)
        XCTAssertEqual(vuRMS([0, 0, 0]), 0)
        let sine: [Float] = (0..<480).map { i in
            sin(Float(i) * 2 * Float.pi * 8 / 480)
        }
        let rms = vuRMS(sine)
        XCTAssertEqual(rms, 0.707, accuracy: 0.03)

        var reading = VuMeterReading()
        reading = vuBallistics(
            previous: reading,
            leftRms: 1,
            rightRms: 1,
            leftPeak: 1,
            rightPeak: 1,
            dt: 0.010
        )
        XCTAssertGreaterThan(reading.leftRms, 0.5)
        let afterAttack = reading.leftRms
        reading = vuBallistics(
            previous: reading,
            leftRms: 0,
            rightRms: 0,
            leftPeak: 0,
            rightPeak: 0,
            dt: 0.010
        )
        XCTAssertGreaterThan(reading.leftRms, afterAttack * 0.8)
        XCTAssertLessThan(reading.leftRms, afterAttack)

        let fromFFI = VuMeterReading(levels: [0.2, 0.3, 0.9, 0.8])
        XCTAssertEqual(fromFFI.leftPeak, 0.9)
        XCTAssertEqual(fromFFI.rightRms, 0.3)
    }

    func testCompanionEqStateAndAutoHide() {
        let local = companionEqState(showingCompanion: false)
        XCTAssertFalse(local.localAudioOnly)
        XCTAssertTrue(local.slidersEnabled)
        XCTAssertNil(local.indicator)

        let companion = companionEqState(showingCompanion: true)
        XCTAssertTrue(companion.localAudioOnly)
        XCTAssertFalse(companion.slidersEnabled)
        XCTAssertEqual(companion.indicator, "LOCAL AUDIO ONLY")

        XCTAssertTrue(shouldAutoHideEq(showingCompanion: true, autoHideEnabled: true, eqVisible: true))
        XCTAssertFalse(shouldAutoHideEq(showingCompanion: true, autoHideEnabled: false, eqVisible: true))
        XCTAssertFalse(shouldAutoHideEq(showingCompanion: false, autoHideEnabled: true, eqVisible: true))
        XCTAssertTrue(shouldRestoreEq(showingCompanion: false, autoHideEnabled: true, hiddenByCompanion: true))
        XCTAssertFalse(shouldRestoreEq(showingCompanion: true, autoHideEnabled: true, hiddenByCompanion: true))
    }

    func testCompanionSeekAndVolumeRouting() {
        XCTAssertEqual(
            companionSeekRoute(
                showingCompanion: false,
                source: .spotify,
                spotifyWebAPIReady: true,
                youtubeBridgeConnected: false
            ),
            .local
        )
        XCTAssertEqual(
            companionSeekRoute(
                showingCompanion: true,
                source: .spotify,
                spotifyWebAPIReady: true,
                youtubeBridgeConnected: false
            ),
            .spotifyWebAPI
        )
        XCTAssertEqual(
            companionVolumeRoute(
                showingCompanion: true,
                source: .spotify,
                spotifyWebAPIReady: false,
                youtubeBridgeConnected: false
            ),
            .spotifyAppleScript
        )
        XCTAssertEqual(
            companionSeekRoute(
                showingCompanion: true,
                source: .youtubeMusic,
                spotifyWebAPIReady: false,
                youtubeBridgeConnected: true
            ),
            .youtubeBridge
        )
        XCTAssertEqual(
            companionVolumeRoute(
                showingCompanion: true,
                source: .youtubeMusic,
                spotifyWebAPIReady: false,
                youtubeBridgeConnected: false
            ),
            .unavailable
        )
        XCTAssertFalse(companionControlEnabled(.unavailable))
        XCTAssertTrue(companionControlEnabled(.spotifyAppleScript))
    }

    func testCompanionControlThrottleAndDragDisplay() {
        XCTAssertTrue(shouldSendCompanionControl(now: 1.0, lastSent: nil, force: false))
        XCTAssertFalse(shouldSendCompanionControl(now: 1.05, lastSent: 1.0, interval: 0.12, force: false))
        XCTAssertTrue(shouldSendCompanionControl(now: 1.13, lastSent: 1.0, interval: 0.12, force: false))
        XCTAssertTrue(shouldSendCompanionControl(now: 1.01, lastSent: 1.0, interval: 0.12, force: true))

        XCTAssertEqual(
            companionDisplayedValue(live: 10, pending: 40, dragging: true, dragValue: 42),
            42
        )
        XCTAssertEqual(
            companionDisplayedValue(live: 10, pending: 40, dragging: false, dragValue: nil),
            40
        )
        XCTAssertEqual(
            companionDisplayedValue(live: 10, pending: nil, dragging: false, dragValue: nil),
            10
        )
        XCTAssertFalse(
            companionPendingSettled(live: 10, pending: 40, elapsed: 0.2, tolerance: 1.25)
        )
        XCTAssertTrue(
            companionPendingSettled(live: 39.5, pending: 40, elapsed: 0.2, tolerance: 1.25)
        )
        XCTAssertTrue(
            companionPendingSettled(live: 10, pending: 40, elapsed: 2.0, tolerance: 1.25)
        )
        XCTAssertEqual(spotifyVolumeFraction(78), 0.78, accuracy: 0.001)
        XCTAssertEqual(spotifyVolumeFraction(0.5), 0.5, accuracy: 0.001)
    }

    func testParseSpotifyVolumeFromPipeDump() {
        let track = parseSpotifyOutput("playing|Nude|Radiohead|234000|12.5|64")
        XCTAssertEqual(track?.volume ?? -1, 0.64, accuracy: 0.001)
        XCTAssertEqual(track?.positionSecs ?? 0, 12.5, accuracy: 0.01)
    }

    func testSpotifyContextParsingPagingAndIndex() {
        let player = """
        {
          "context": { "type": "playlist", "uri": "spotify:playlist:pl1" },
          "item": { "uri": "spotify:track:def", "name": "Weird Fishes" }
        }
        """.data(using: .utf8)!
        let context = parseSpotifyPlayerJSON(player)
        XCTAssertEqual(context?.type, "playlist")
        XCTAssertEqual(context?.id, "pl1")
        XCTAssertEqual(context?.currentURI, "spotify:track:def")
        XCTAssertTrue(context?.canLoadList == true)
        XCTAssertEqual(spotifyContextID(from: "spotify:album:alb9"), "alb9")
        XCTAssertNil(spotifyContextID(from: "spotify:artist:xyz"))
        XCTAssertEqual(spotifyResolveContext(type: "artist", uri: "spotify:artist:xyz").id, "xyz")
        XCTAssertTrue(spotifyResolveContext(type: "artist", uri: "spotify:artist:xyz").canLoadList)
        XCTAssertEqual(
            spotifyResolveContext(type: "", uri: "").uri,
            spotifyLikedSongsURI
        )
        XCTAssertEqual(
            spotifyResolveContext(type: "collection", uri: "spotify:user:eli:collection").kind,
            .collection
        )
        XCTAssertTrue(
            spotifySameContextURI("spotify:user:eli:playlist:pl1", "spotify:playlist:pl1")
        )
        XCTAssertTrue(
            spotifySameContextURI(
                "https://open.spotify.com/playlist/pl1",
                "spotify:playlist:pl1"
            )
        )

        let page1 = """
        {
          "items": [
            { "track": { "name": "Nude", "uri": "spotify:track:abc", "duration_ms": 255000, "artists": [{ "name": "Radiohead" }] } },
            { "track": { "name": "Weird Fishes", "uri": "spotify:track:def", "duration_ms": 318000, "artists": [{ "name": "Radiohead" }] } }
          ],
          "total": 3,
          "offset": 0,
          "next": "https://api.spotify.com/v1/playlists/pl1/items?offset=2"
        }
        """.data(using: .utf8)!
        let parsed1 = parseSpotifyPlaylistItemsJSON(page1)
        XCTAssertEqual(parsed1?.items.count, 2)
        XCTAssertEqual(parsed1?.nextOffset, 2)
        XCTAssertEqual(parsed1?.total, 3)

        let renamed = """
        {
          "items": [
            {
              "item": {
                "name": "What's the Use?",
                "uri": "spotify:track:2dgrYdgguVZKeCsrVb9XEs",
                "duration_ms": 212000,
                "artists": [{ "name": "Mac Miller" }]
              },
              "track": true
            }
          ],
          "total": 1,
          "offset": 0
        }
        """.data(using: .utf8)!
        let parsedRenamed = parseSpotifyPlaylistItemsJSON(renamed)
        XCTAssertEqual(parsedRenamed?.items.count, 1)
        XCTAssertEqual(parsedRenamed?.items.first?.title, "What's the Use?")
        XCTAssertEqual(parsedRenamed?.items.first?.uri, "spotify:track:2dgrYdgguVZKeCsrVb9XEs")

        var list = SpotifyContextList(contextURI: "spotify:playlist:pl1", name: "In Rainbows")
        list = mergeSpotifyContextPage(list, page: parsed1!)
        XCTAssertEqual(list.items.count, 2)
        XCTAssertEqual(spotifyCurrentTrackIndex(items: list.items, currentURI: "spotify:track:def"), 1)

        let page2 = """
        {
          "items": [
            { "track": { "name": "All I Need", "uri": "spotify:track:ghi", "duration_ms": 228000, "artists": [{ "name": "Radiohead" }] } }
          ],
          "total": 3,
          "offset": 2
        }
        """.data(using: .utf8)!
        list = mergeSpotifyContextPage(list, page: parseSpotifyPlaylistItemsJSON(page2, offset: 2)!)
        XCTAssertEqual(list.items.count, 3)
        XCTAssertEqual(list.items.last?.title, "All I Need")
        XCTAssertNil(parseSpotifyPlaylistItemsJSON(page2, offset: 2)?.nextOffset)

        let meta = parseSpotifyPlaylistMetaJSON(Data("{\"name\":\"In Rainbows\",\"snapshot_id\":\"snap1\"}".utf8))
        XCTAssertEqual(meta?.name, "In Rainbows")
        XCTAssertEqual(meta?.snapshotID, "snap1")
        list.snapshotID = "snap1"
        XCTAssertTrue(spotifyContextCacheHit(cached: list, contextURI: "spotify:playlist:pl1", snapshotID: "snap1"))
        XCTAssertFalse(spotifyContextCacheHit(cached: list, contextURI: "spotify:playlist:pl1", snapshotID: "snap2"))
        XCTAssertTrue(spotifyContextUnavailable(status: 403))
        XCTAssertEqual(parseSpotifyAlbumMetaJSON(Data("{\"name\":\"In Rainbows\"}".utf8)), "In Rainbows")

        let album = """
        {
          "items": [
            { "name": "Second", "uri": "spotify:track:b", "disc_number": 1, "track_number": 2, "duration_ms": 1000 },
            { "name": "First", "uri": "spotify:track:a", "disc_number": 1, "track_number": 1, "duration_ms": 1000 },
            { "name": "Disc Two", "uri": "spotify:track:c", "disc_number": 2, "track_number": 1, "duration_ms": 1000 }
          ],
          "total": 3,
          "offset": 0
        }
        """.data(using: .utf8)!
        XCTAssertEqual(
            parseSpotifyAlbumTracksJSON(album)?.items.map(\.title),
            ["First", "Second", "Disc Two"]
        )

        let liked = """
        {
          "items": [
            { "track": { "name": "Newest", "uri": "spotify:track:n", "duration_ms": 1000, "artists": [{ "name": "A" }] } },
            { "track": { "name": "Older", "uri": "spotify:track:o", "duration_ms": 1000, "artists": [{ "name": "A" }] } }
          ],
          "total": 2,
          "offset": 0
        }
        """.data(using: .utf8)!
        XCTAssertEqual(parseSpotifySavedTracksJSON(liked)?.items.map(\.title), ["Newest", "Older"])
    }

    func testSpotifyRetryAfterAndUnauthorizedRefresh() {
        XCTAssertEqual(spotifyRetryAfterSeconds(header: "7", attempt: 0), 7)
        XCTAssertEqual(spotifyRetryAfterSeconds(header: nil, attempt: 0), 1)
        XCTAssertEqual(spotifyRetryAfterSeconds(header: "", attempt: 3), 8)
        XCTAssertTrue(spotifyShouldRefreshAfterUnauthorized(status: 401, alreadyRetried: false))
        XCTAssertFalse(spotifyShouldRefreshAfterUnauthorized(status: 401, alreadyRetried: true))
        XCTAssertFalse(spotifyShouldRefreshAfterUnauthorized(status: 429, alreadyRetried: false))
    }

    func testListPagerCancelsWhenContextChangesMidFetch() {
        var cursor = SpotifyListFetchCursor(
            generation: 1,
            contextURI: "spotify:playlist:swimming",
            nextOffset: 50
        )
        XCTAssertTrue(
            spotifyShouldApplyListPage(
                cursor: cursor,
                generation: 1,
                contextURI: "spotify:user:eli:playlist:swimming"
            )
        )
        cursor = spotifyCancelListPager(cursor: cursor, newContextURI: "spotify:album:circles")
        XCTAssertEqual(cursor.generation, 2)
        XCTAssertNil(cursor.nextOffset)
        XCTAssertFalse(
            spotifyShouldApplyListPage(
                cursor: cursor,
                generation: 1,
                contextURI: "spotify:playlist:swimming"
            )
        )
        XCTAssertTrue(
            spotifyShouldApplyListPage(
                cursor: cursor,
                generation: 2,
                contextURI: "spotify:album:circles"
            )
        )
        let page = SpotifyContextPage(items: [], total: 120, offset: 50, nextOffset: 100)
        cursor = spotifyAdvanceListPager(cursor: cursor, page: page)
        XCTAssertEqual(cursor.nextOffset, 100)
    }

    func testAutoScrollYieldsToRecentManualScroll() {
        XCTAssertTrue(companionShouldAutoScrollNowPlaying(now: 10, lastManualScrollAt: nil))
        XCTAssertFalse(companionShouldAutoScrollNowPlaying(now: 10, lastManualScrollAt: 8))
        XCTAssertTrue(companionShouldAutoScrollNowPlaying(now: 12, lastManualScrollAt: 8))
    }

    func testYtmListSwapAndUnavailableNote() {
        let first = YtmBridgeState(
            title: "Nude",
            queue: [YtmQueueItem(title: "Nude", artist: "Radiohead", videoId: "aaa")],
            playlistTitle: "In Rainbows"
        )
        let swapped = YtmBridgeState(
            title: "Intro",
            queue: [YtmQueueItem(title: "Intro", artist: "Mac Miller", videoId: "zzz")],
            playlistTitle: "Swimming"
        )
        XCTAssertTrue(ytmShouldSwapList(previous: first, next: swapped))
        XCTAssertFalse(ytmShouldSwapList(previous: first, next: first))
        XCTAssertEqual(ytmListUnavailableNote, "YouTube Music doesn't share this list.")

        let unavailable = """
        {
          "type": "state",
          "title": "Nude",
          "artist": "Radiohead",
          "playing": true,
          "queue": [],
          "playlistTitle": "In Rainbows",
          "listUnavailable": true
        }
        """.data(using: .utf8)!
        let decoded = decodeYtmBridgeState(unavailable)
        XCTAssertEqual(decoded?.listUnavailable, true)
        XCTAssertTrue(decoded?.queue.isEmpty == true)
        XCTAssertTrue(ytmShouldSwapList(previous: first, next: decoded!))
    }

    func testPreferredSourceCycle() {
        XCTAssertEqual(
            companionOwner(
                localState: .stopped,
                followEnabled: true,
                external: ExternalTrack(source: .spotify, title: "Nude", artist: "Radiohead"),
                preferred: .local
            ),
            .local
        )
        XCTAssertEqual(
            nextPreferredSource(current: .local, spotifyAvailable: true, youtubeAvailable: true),
            .spotify
        )
        XCTAssertEqual(
            nextPreferredSource(current: .spotify, spotifyAvailable: true, youtubeAvailable: false),
            .local
        )
        XCTAssertEqual(
            nextPreferredSource(current: .spotify, spotifyAvailable: true, youtubeAvailable: true),
            .youtubeMusic
        )
    }
}
