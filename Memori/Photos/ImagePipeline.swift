import AVFoundation
import Photos
import UIKit

/// Screen-sized image loading with look-ahead caching for the swipe deck.
final class ImagePipeline {
    static let shared = ImagePipeline()

    private let manager = PHCachingImageManager()
    private var cached: [PHAsset] = []
    /// Last full-size images shown on cards, so a button-triggered fly-off can reuse them.
    private var recent: [(id: String, image: UIImage)] = []

    private let options: PHImageRequestOptions = {
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        return o
    }()

    private let thumbOptions: PHImageRequestOptions = {
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        return o
    }()

    init() {
        manager.allowsCachingHighQualityImages = false
    }

    var cardSize: CGSize = {
        let screen = UIScreen.main
        let b = screen.bounds.size
        return CGSize(width: b.width * screen.scale, height: b.height * screen.scale)
    }()

    /// Keeps exactly `assets` warm in the cache.
    func prefetch(_ assets: [PHAsset]) {
        let new = Set(assets.map(\.localIdentifier))
        let old = Set(cached.map(\.localIdentifier))
        let stop = cached.filter { !new.contains($0.localIdentifier) }
        let start = assets.filter { !old.contains($0.localIdentifier) }
        if !stop.isEmpty {
            manager.stopCachingImages(for: stop, targetSize: cardSize, contentMode: .aspectFit, options: options)
        }
        if !start.isEmpty {
            manager.startCachingImages(for: start, targetSize: cardSize, contentMode: .aspectFit, options: options)
        }
        cached = assets
    }

    func remember(_ image: UIImage, for id: String) {
        recent.removeAll { $0.id == id }
        recent.append((id, image))
        if recent.count > 6 { recent.removeFirst() }
    }

    func cachedImage(for asset: PHAsset) -> UIImage? {
        recent.last { $0.id == asset.localIdentifier }?.image
    }

    /// Yields a fast degraded image first, then the full-quality one.
    func images(for asset: PHAsset, thumbnail: CGSize? = nil) -> AsyncStream<UIImage> {
        Self.request(
            manager, asset: asset,
            size: thumbnail ?? cardSize,
            mode: thumbnail == nil ? .aspectFit : .aspectFill,
            options: thumbnail == nil ? options : thumbOptions
        )
    }

    /// Nonisolated: Photos may call result handlers on a background queue (e.g. iCloud downloads).
    private nonisolated static func request(_ manager: PHCachingImageManager, asset: PHAsset, size: CGSize, mode: PHImageContentMode, options: PHImageRequestOptions) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let id = manager.requestImage(for: asset, targetSize: size, contentMode: mode, options: options) { image, info in
                if let image { continuation.yield(image) }
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let failed = info?[PHImageErrorKey] != nil || (info?[PHImageCancelledKey] as? Bool) == true
                if !degraded || failed { continuation.finish() }
            }
            continuation.onTermination = { _ in manager.cancelImageRequest(id) }
        }
    }

    func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        await Self.requestPlayerItem(manager, asset: asset)
    }

    @concurrent
    private nonisolated static func requestPlayerItem(_ manager: PHCachingImageManager, asset: PHAsset) async -> AVPlayerItem? {
        let opts = PHVideoRequestOptions()
        opts.isNetworkAccessAllowed = true
        opts.deliveryMode = .automatic
        return await withCheckedContinuation { cont in
            manager.requestPlayerItem(forVideo: asset, options: opts) { item, _ in
                cont.resume(returning: item)
            }
        }
    }
}
