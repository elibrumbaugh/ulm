import XCTest
@testable import UlmCore

final class OpenPanelContentTests: XCTestCase {
    func testOpenPanelAllowsAudioPlaylistsFoldersAndSkins() {
        let config = filePanelConfiguration(for: .open)
        XCTAssertEqual(config.prompt, "Open")
        XCTAssertTrue(config.allowsMultipleSelection)
        XCTAssertTrue(config.canChooseDirectories)
        XCTAssertTrue(config.canChooseFiles)
        XCTAssertTrue(config.includeFolders)
        XCTAssertFalse(config.filenameExtensions.isEmpty)
        XCTAssertTrue(config.filenameExtensions.contains("mp3"))
        XCTAssertTrue(config.filenameExtensions.contains("flac"))
        XCTAssertTrue(config.filenameExtensions.contains("m3u"))
        XCTAssertTrue(config.filenameExtensions.contains("wsz"))
    }

    func testAddPanelAllowsAudioPlaylistsAndFolders() {
        let config = filePanelConfiguration(for: .add)
        XCTAssertEqual(config.prompt, "Add")
        XCTAssertTrue(config.allowsMultipleSelection)
        XCTAssertTrue(config.canChooseDirectories)
        XCTAssertTrue(config.filenameExtensions.contains("wav"))
        XCTAssertTrue(config.filenameExtensions.contains("pls"))
        XCTAssertFalse(config.filenameExtensions.contains("wsz"))
    }

    func testSkinPanelAllowsArchivesAndDirectories() {
        let config = filePanelConfiguration(for: .skin)
        XCTAssertEqual(config.prompt, "Load")
        XCTAssertFalse(config.allowsMultipleSelection)
        XCTAssertTrue(config.canChooseDirectories)
        XCTAssertTrue(config.canChooseFiles)
        XCTAssertEqual(Set(config.filenameExtensions), Set(CompactFileTypes.skin))
        XCTAssertFalse(config.filenameExtensions.isEmpty)
    }
}
