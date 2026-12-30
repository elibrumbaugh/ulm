import AppKit
import AVFoundation
import Foundation
import UlmCore

/// Loads and caches album art for Mini. Missing art stays nil so the grille can draw.
final class AlbumArtStore {
    private var memory: [String: NSImage] = [:]
    private var inflight: Set<String> = []
    private var failed: Set<String> = []
    var onUpdate: (() -> Void)?

    func image(for key: String) -> NSImage? {
        memory[key]
    }

    func requestRemote(urlString: String, key: String) {
        guard !urlString.isEmpty, memory[key] == nil, !inflight.contains(key), !failed.contains(key) else { return }
        guard let url = URL(string: urlString) else {
            failed.insert(key)
            return
        }
        inflight.insert(key)
        URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.inflight.remove(key)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if let data, (200..<300).contains(status) || status == 0, let image = NSImage(data: data), image.size.width > 1 {
                    self.memory[key] = image
                    self.onUpdate?()
                    return
                }
                if urlString.contains("maxresdefault.jpg") {
                    let fallback = urlString.replacingOccurrences(of: "maxresdefault.jpg", with: "hqdefault.jpg")
                    self.requestRemote(urlString: fallback, key: key)
                    return
                }
                self.failed.insert(key)
            }
        }.resume()
    }

    func requestLocal(path: String, key: String) {
        guard !path.isEmpty, memory[key] == nil, !inflight.contains(key), !failed.contains(key) else { return }
        inflight.insert(key)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let image = Self.readLocalArtwork(path: path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.inflight.remove(key)
                if let image {
                    self.memory[key] = image
                    self.onUpdate?()
                } else {
                    self.failed.insert(key)
                    self.onUpdate?()
                }
            }
        }
    }

    /// AVFoundation embedded artwork. The Rust core currently exposes tags, not pictures.
    static func readLocalArtwork(path: String) -> NSImage? {
        let url = URL(fileURLWithPath: path)
        let asset = AVURLAsset(url: url)
        let items = AVMetadataItem.metadataItems(
            from: asset.commonMetadata,
            withKey: AVMetadataKey.commonKeyArtwork,
            keySpace: .common
        )
        for item in items {
            if let data = item.dataValue, let image = NSImage(data: data) {
                return image
            }
            if let data = item.value as? Data, let image = NSImage(data: data) {
                return image
            }
        }
        for item in asset.metadata {
            if item.commonKey == .commonKeyArtwork {
                if let data = item.dataValue, let image = NSImage(data: data) {
                    return image
                }
            }
        }
        return nil
    }
}

/// Resolve the Mini art identity and source for the current playback owner.
struct MiniArtRequest: Equatable {
    var key: String
    var remoteURL: String
    var localPath: String
}

func miniArtRequest(
    showingCompanion: Bool,
    companion: ExternalTrack?,
    spotifyImages: [SpotifyAlbumImage],
    neededSide: Int,
    localPath: String
) -> MiniArtRequest {
    if showingCompanion, let companion {
        if companion.source == .spotify {
            if let picked = spotifyPickAlbumImage(spotifyImages, neededSide: neededSide) {
                return MiniArtRequest(key: "spotify:\(picked.url)", remoteURL: picked.url, localPath: "")
            }
            if !companion.artworkURL.isEmpty {
                return MiniArtRequest(
                    key: "spotify-as:\(companion.artworkURL)",
                    remoteURL: companion.artworkURL,
                    localPath: ""
                )
            }
        }
        if companion.source == .youtubeMusic {
            let url = ytmHighResThumbnail(companion.artworkURL)
            if !url.isEmpty {
                return MiniArtRequest(key: "ytm:\(url)", remoteURL: url, localPath: "")
            }
        }
        return MiniArtRequest(key: "none", remoteURL: "", localPath: "")
    }
    if !localPath.isEmpty {
        return MiniArtRequest(key: "local:\(localPath)", remoteURL: "", localPath: localPath)
    }
    return MiniArtRequest(key: "none", remoteURL: "", localPath: "")
}
