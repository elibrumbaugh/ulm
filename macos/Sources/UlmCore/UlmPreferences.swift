import Foundation

/// Process-wide preferences. Snapshot mode swaps in an isolated suite so
/// `--snapshot` cannot rewrite a developer's real `UserDefaults`.
public enum UlmPreferences {
    public static let scaleKey = "ulm.scale"
    public static let appearanceKey = "ulm.appearance"
    public static let preferredSourceKey = "ulm.preferredSource"
    public static let followExternalKey = "ulm.followExternal"
    public static let liveVisualizerKey = "ulm.liveVisualizer"
    public static let alwaysOnTopKey = "ulm.alwaysOnTop"
    public static let autoHideEqKey = "ulm.autoHideEqCompanion"
    public static let globalHotkeysKey = "ulm.globalHotkeys"
    public static let menuBarKey = "ulm.menuBar"
    public static let menuBarTitleKey = "ulm.menuBarTitle"
    public static let menuBarTitleStyleKey = "ulm.menuBarTitleStyle"

    public static let snapshotSuiteName = "ulm.snapshot"

    /// Active store. Production uses `UserDefaults.standard`.
    public static var store: UserDefaults = .standard

    /// Point persistence at a throwaway suite and clear it.
    @discardableResult
    public static func isolateSnapshotStore(suiteName: String = snapshotSuiteName) -> UserDefaults {
        let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults()
        defaults.removePersistentDomain(forName: suiteName)
        store = defaults
        return defaults
    }

    public static func restoreStandardStore() {
        store = .standard
    }
}
