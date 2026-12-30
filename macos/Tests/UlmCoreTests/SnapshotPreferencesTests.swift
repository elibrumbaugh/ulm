import XCTest
@testable import UlmCore

final class SnapshotPreferencesTests: XCTestCase {
    override func tearDown() {
        UlmPreferences.restoreStandardStore()
        super.tearDown()
    }

    func testSnapshotSuiteDoesNotRewriteStandardDefaults() {
        let standard = UserDefaults.standard
        let previousScale = standard.object(forKey: UlmPreferences.scaleKey)
        let previousSource = standard.object(forKey: UlmPreferences.preferredSourceKey)
        let previousAppearance = standard.object(forKey: UlmPreferences.appearanceKey)

        standard.set(2.0, forKey: UlmPreferences.scaleKey)
        standard.set("spotify", forKey: UlmPreferences.preferredSourceKey)
        standard.set("charcoal", forKey: UlmPreferences.appearanceKey)

        let suite = "ulm.snapshot.tests.\(UUID().uuidString)"
        let isolated = UlmPreferences.isolateSnapshotStore(suiteName: suite)
        isolated.set(1.0, forKey: UlmPreferences.scaleKey)
        isolated.set("local", forKey: UlmPreferences.preferredSourceKey)
        isolated.set("bone", forKey: UlmPreferences.appearanceKey)
        UlmPreferences.store.set(1.25, forKey: UlmPreferences.scaleKey)

        XCTAssertEqual(standard.double(forKey: UlmPreferences.scaleKey), 2.0, accuracy: 0.001)
        XCTAssertEqual(standard.string(forKey: UlmPreferences.preferredSourceKey), "spotify")
        XCTAssertEqual(standard.string(forKey: UlmPreferences.appearanceKey), "charcoal")
        XCTAssertEqual(isolated.double(forKey: UlmPreferences.scaleKey), 1.25, accuracy: 0.001)
        XCTAssertEqual(isolated.string(forKey: UlmPreferences.preferredSourceKey), "local")

        isolated.removePersistentDomain(forName: suite)
        restore(standard, key: UlmPreferences.scaleKey, value: previousScale)
        restore(standard, key: UlmPreferences.preferredSourceKey, value: previousSource)
        restore(standard, key: UlmPreferences.appearanceKey, value: previousAppearance)
    }

    private func restore(_ defaults: UserDefaults, key: String, value: Any?) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
