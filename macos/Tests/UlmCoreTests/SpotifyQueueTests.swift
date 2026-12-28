import XCTest
@testable import UlmCore

final class SpotifyQueueTests: XCTestCase {
    func testPKCEChallengeMatchesRFC7636AppendixB() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        XCTAssertEqual(
            pkceChallengeS256(verifier),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        )
    }

    func testPKCEVerifierUsesUnreservedAlphabet() {
        let verifier = pkceVerifier(from: Array(0..<64))
        XCTAssertEqual(verifier.count, 64)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        XCTAssertTrue(verifier.unicodeScalars.allSatisfy { allowed.contains($0) })
        let pair = PKCEPair(verifier: verifier, challenge: pkceChallengeS256(verifier))
        XCTAssertEqual(pair.challenge, pkceChallengeS256(verifier))
        XCTAssertFalse(pair.challenge.contains("+"))
        XCTAssertFalse(pair.challenge.contains("/"))
        XCTAssertFalse(pair.challenge.contains("="))
    }

    func testAuthorizeURLContainsPKCEAndLoopbackRedirect() {
        let url = spotifyAuthorizeURL(clientID: "abc123", challenge: "chal", state: "xyz")
        let text = url?.absoluteString ?? ""
        XCTAssertTrue(text.contains("client_id=abc123"))
        XCTAssertTrue(text.contains("code_challenge=chal"))
        XCTAssertTrue(text.contains("code_challenge_method=S256"))
        XCTAssertTrue(text.contains("127.0.0.1"))
        XCTAssertTrue(text.contains("user-read-playback-state"))
        XCTAssertTrue(text.contains("user-modify-playback-state"))
        XCTAssertTrue(text.contains("user-library-modify"))
        XCTAssertTrue(text.contains("playlist-read-private"))
        XCTAssertTrue(text.contains("playlist-read-collaborative"))
    }

    func testParseQueueJSON() {
        let json = """
        {
          "currently_playing": {
            "name": "Nude",
            "duration_ms": 255000,
            "uri": "spotify:track:1",
            "artists": [{ "name": "Radiohead" }]
          },
          "queue": [
            {
              "name": "Weird Fishes",
              "duration_ms": 318000,
              "uri": "spotify:track:2",
              "artists": [{ "name": "Radiohead" }]
            },
            {
              "name": "All I Need",
              "duration_ms": 228000,
              "artists": [{ "name": "Radiohead" }]
            }
          ]
        }
        """.data(using: .utf8)!
        let queue = parseSpotifyQueueJSON(json)
        XCTAssertEqual(queue?.currentlyPlaying?.title, "Nude")
        XCTAssertEqual(queue?.currentlyPlaying?.artist, "Radiohead")
        XCTAssertEqual(queue?.currentlyPlaying?.durationSecs ?? 0, 255, accuracy: 0.01)
        XCTAssertEqual(queue?.upcoming.count, 2)
        XCTAssertEqual(queue?.rows.count, 3)
        XCTAssertEqual(queue?.upcoming.first?.displayTitle, "Weird Fishes — Radiohead")
        XCTAssertNil(parseSpotifyQueueJSON(Data("[]".utf8)))
    }

    func testParseOAuthCallback() {
        let url = URL(string: "http://127.0.0.1:43821/callback?code=tok&state=s1")!
        let parsed = parseOAuthCallback(url)
        XCTAssertEqual(parsed.code, "tok")
        XCTAssertEqual(parsed.state, "s1")
        XCTAssertNil(parsed.error)
    }
}
