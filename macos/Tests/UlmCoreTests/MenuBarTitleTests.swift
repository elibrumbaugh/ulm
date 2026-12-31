import XCTest
@testable import UlmCore

final class MenuBarTitleTests: XCTestCase {
    /// One unit of width per extended grapheme cluster. Enough to test
    /// truncation without AppKit font metrics.
    private func clusterWidth(_ text: String) -> Double {
        Double(text.count)
    }

    func testTitleStyleUsesTitleAlone() {
        XCTAssertEqual(
            formatMenuBarTitle(title: "Nude", artist: "Radiohead", style: .title),
            "Nude"
        )
    }

    func testArtistTitleAndTitleArtistStyles() {
        XCTAssertEqual(
            formatMenuBarTitle(title: "Nude", artist: "Radiohead", style: .artistTitle),
            "Radiohead – Nude"
        )
        XCTAssertEqual(
            formatMenuBarTitle(title: "Nude", artist: "Radiohead", style: .titleArtist),
            "Nude – Radiohead"
        )
    }

    func testMissingArtistDropsTheSeparator() {
        XCTAssertEqual(formatMenuBarTitle(title: "Nude", artist: nil, style: .artistTitle), "Nude")
        XCTAssertEqual(formatMenuBarTitle(title: "Nude", artist: "  ", style: .titleArtist), "Nude")
        XCTAssertEqual(formatMenuBarTitle(title: "Nude", artist: "", style: .title), "Nude")
    }

    func testMissingTitleFallsBackToArtist() {
        XCTAssertEqual(formatMenuBarTitle(title: nil, artist: "Radiohead", style: .title), "Radiohead")
        XCTAssertEqual(formatMenuBarTitle(title: "  ", artist: "Radiohead", style: .artistTitle), "Radiohead")
        XCTAssertEqual(formatMenuBarTitle(title: "", artist: "Radiohead", style: .titleArtist), "Radiohead")
    }

    func testMissingTitleAndArtistYieldsEmpty() {
        XCTAssertEqual(formatMenuBarTitle(title: nil, artist: nil, style: .artistTitle), "")
        XCTAssertEqual(formatMenuBarTitle(title: " ", artist: "\n", style: .title), "")
    }

    func testIdleHidesTheTitle() {
        let text = menuBarDisplayTitle(
            hasCurrentTrack: false,
            title: "Nude",
            artist: "Radiohead",
            style: .artistTitle,
            maxWidth: 40,
            measure: clusterWidth
        )
        XCTAssertEqual(text, "")
    }

    func testShortTitleIsNotTruncated() {
        XCTAssertEqual(
            truncateMenuBarTitle("Nude", maxWidth: 10, measure: clusterWidth),
            "Nude"
        )
    }

    func testTruncationAddsEllipsisAndRespectsMaxWidth() {
        let truncated = truncateMenuBarTitle(
            "Weird Fishes / Arpeggi",
            maxWidth: 10,
            measure: clusterWidth
        )
        XCTAssertTrue(truncated.hasSuffix(menuBarTitleEllipsis))
        XCTAssertLessThanOrEqual(clusterWidth(truncated), 10)
        XCTAssertNotEqual(truncated, "Weird Fishes / Arpeggi")
        XCTAssertEqual(truncated, "Weird Fis…")
    }

    func testVeryLongStringTruncatesWithoutOverflow() {
        let long = String(repeating: "A", count: 4_000)
        let truncated = truncateMenuBarTitle(long, maxWidth: 24, measure: clusterWidth)
        XCTAssertEqual(truncated.count, 24)
        XCTAssertTrue(truncated.hasSuffix(menuBarTitleEllipsis))
        XCTAssertLessThanOrEqual(clusterWidth(truncated), 24)
        XCTAssertEqual(String(truncated.dropLast()), String(repeating: "A", count: 23))
    }

    func testRTLTextTruncatesOnGraphemeClusters() {
        let hebrew = "שיר ארוך מאוד של רדיוהד על האלבום"
        let truncated = truncateMenuBarTitle(hebrew, maxWidth: 12, measure: clusterWidth)
        XCTAssertTrue(truncated.hasSuffix(menuBarTitleEllipsis))
        XCTAssertLessThanOrEqual(clusterWidth(truncated), 12)
        XCTAssertFalse(truncated.contains("\u{FFFD}"))
        // The kept prefix is a prefix of the original logical string.
        let prefix = String(truncated.dropLast())
        XCTAssertTrue(hebrew.hasPrefix(prefix))
        XCTAssertEqual(prefix.count + 1, truncated.count)
    }

    func testArabicAndCombiningMarksStayIntact() {
        let arabic = "أغنية طويلة جداً للفنان"
        let truncated = truncateMenuBarTitle(arabic, maxWidth: 8, measure: clusterWidth)
        XCTAssertLessThanOrEqual(clusterWidth(truncated), 8)
        XCTAssertTrue(truncated.hasSuffix(menuBarTitleEllipsis) || truncated == arabic)

        let composed = "e\u{0301}e\u{0301}e\u{0301}e\u{0301}e\u{0301}e\u{0301}"
        XCTAssertEqual(composed.count, 6)
        let cut = truncateMenuBarTitle(composed, maxWidth: 4, measure: clusterWidth)
        XCTAssertEqual(cut, "e\u{0301}e\u{0301}e\u{0301}…")
        XCTAssertEqual(cut.count, 4)
    }

    func testZeroWidthYieldsEmpty() {
        XCTAssertEqual(truncateMenuBarTitle("Nude", maxWidth: 0, measure: clusterWidth), "")
        XCTAssertEqual(truncateMenuBarTitle("Nude", maxWidth: -4, measure: clusterWidth), "")
    }

    func testNowPlayingLineIncludesSource() {
        XCTAssertEqual(
            menuBarNowPlayingLine(title: "Nude", artist: "Radiohead", source: "Spotify"),
            "Nude · Radiohead · Spotify"
        )
        XCTAssertEqual(
            menuBarNowPlayingLine(title: "study-no-4", artist: "", source: "Local"),
            "study-no-4 · Local"
        )
        XCTAssertEqual(
            menuBarNowPlayingLine(title: "", artist: "", source: "Local"),
            "Local"
        )
        XCTAssertEqual(menuBarNowPlayingLine(title: nil, artist: nil, source: ""), "Not playing")
    }

    func testHeaderTitleAndSubtitle() {
        XCTAssertEqual(menuBarHeaderTitle(hasTrack: false, title: "Nude"), "Not playing")
        XCTAssertEqual(menuBarHeaderTitle(hasTrack: true, title: "  Nude "), "Nude")
        XCTAssertEqual(
            menuBarHeaderSubtitle(
                hasTrack: true,
                artist: "Radiohead",
                album: "In Rainbows",
                source: "Spotify",
                includeAlbum: true
            ),
            "Radiohead · In Rainbows · Spotify"
        )
        XCTAssertEqual(
            menuBarHeaderSubtitle(
                hasTrack: true,
                artist: "Radiohead",
                album: "In Rainbows",
                source: "Spotify",
                includeAlbum: false
            ),
            "Radiohead · Spotify"
        )
        XCTAssertEqual(
            menuBarHeaderSubtitle(
                hasTrack: false,
                artist: "Radiohead",
                album: "In Rainbows",
                source: "Spotify",
                includeAlbum: true
            ),
            ""
        )
    }

    func testMenuWidthAndMarqueePolicy() {
        XCTAssertEqual(menuBarMenuWidth(contentWidth: 180), 240)
        XCTAssertEqual(menuBarMenuWidth(contentWidth: 280), 280)
        XCTAssertEqual(menuBarMenuWidth(contentWidth: 400), 320)
        XCTAssertFalse(menuBarShouldMarquee(reduceMotion: true, textWidth: 400, availableWidth: 200))
        XCTAssertFalse(menuBarShouldMarquee(reduceMotion: false, textWidth: 180, availableWidth: 200))
        XCTAssertTrue(menuBarShouldMarquee(reduceMotion: false, textWidth: 400, availableWidth: 200))
        XCTAssertEqual(menuBarMarqueeDelaySeconds, 1.5)
        XCTAssertEqual(menuBarMarqueeFadePoints, 14)
        XCTAssertEqual(menuBarMarqueePointsPerSecond, 30)
    }

    func testDefaultMaxWidthIsStable() {
        XCTAssertEqual(menuBarTitleMaxWidthPoints, 220)
    }
}
