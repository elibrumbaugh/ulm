import AppKit
import AVFoundation
import Foundation

/// Loads embedded cover art for a local file. Companion sources do not
/// currently publish artwork into Ulm, so those tracks stay text-only.
enum MenuBarArtwork {
    private static var cache: [String: NSImage] = [:]
    private static var missing: Set<String> = []

    static func image(for path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }
        if let cached = cache[path] { return cached }
        if missing.contains(path) { return nil }
        guard let image = load(path: path) else {
            missing.insert(path)
            return nil
        }
        cache[path] = image
        return image
    }

    static func album(for path: String?) -> String {
        guard let path, !path.isEmpty else { return "" }
        for item in metadata(path: path) where item.commonKey == .commonKeyAlbumName {
            if let value = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return ""
    }

    private static func load(path: String) -> NSImage? {
        for item in metadata(path: path) where item.commonKey == .commonKeyArtwork {
            if let data = item.dataValue, let image = NSImage(data: data) {
                return image
            }
        }
        return nil
    }

    private static func metadata(path: String) -> [AVMetadataItem] {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let semaphore = DispatchSemaphore(value: 0)
        var items: [AVMetadataItem] = []
        Task {
            items = (try? await asset.load(.commonMetadata)) ?? []
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 0.4)
        return items
    }
}
