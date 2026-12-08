import AVFoundation
import CoreLocation
import MemoriKit
import Photos
import SwiftUI
import UniformTypeIdentifiers

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    /// Called once when the user actually sent the items (not on cancel).
    var onCompleted: (() -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let onCompleted {
            vc.completionWithItemsHandler = { _, completed, _, _ in
                guard completed else { return }
                Task { @MainActor in onCompleted() }
            }
        }
        return vc
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// A photo or video ready for the share sheet: the file plus an optional caption.
struct SharePayload: Identifiable {
    let id = UUID()
    let file: URL
    let caption: String?

    var items: [Any] { [file] + (caption.map { [CaptionItem($0)] } ?? []) }
}

/// The caption text, offered only to destinations that take text with the photo (Messages, Mail, LINE...).
/// AirDrop, Save Image, Copy, Print and the like get just the file.
nonisolated final class CaptionItem: NSObject, UIActivityItemSource {
    let text: String

    init(_ text: String) { self.text = text }

    private static let fileOnly: Set<UIActivity.ActivityType> = [
        .airDrop, .saveToCameraRoll, .copyToPasteboard, .print, .assignToContact, .addToReadingList,
    ]

    func activityViewControllerPlaceholderItem(_ vc: UIActivityViewController) -> Any { text }

    func activityViewController(_ vc: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? {
        guard let type else { return text }
        return Self.fileOnly.contains(type) ? nil : text
    }
}

/// Builds the "Shared from Memori · ..." caption from the user's Settings.
enum ShareCaptionBuilder {
    /// nil when captions are turned off.
    static func caption(for asset: PHAsset) async -> String? {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: SettingKey.shareCaption, default: true) else { return nil }
        let detail = defaults.string(forKey: SettingKey.shareCaptionDetail)
            .flatMap(ShareCaption.Detail.init(rawValue:)) ?? .howLongAgo
        var place: String?
        if detail == .place, let location = asset.location {
            place = await locality(of: location)
        }
        return ShareCaption.text(detail: detail, date: asset.creationDate, place: place)
    }

    /// The town or city at a location, or nil if geocoding fails or takes over `timeout`.
    private static func locality(of location: CLLocation, timeout: Duration = .seconds(2)) async -> String? {
        let geocoder = CLGeocoder()
        let once = ResumeOnce()
        return await withCheckedContinuation { cont in
            once.continuation = cont
            geocoder.reverseGeocodeLocation(location) { marks, _ in
                let name = marks?.first.flatMap { $0.locality ?? $0.subAdministrativeArea ?? $0.administrativeArea }
                Task { @MainActor in once.finish(name) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                if once.finish(nil) { geocoder.cancelGeocode() }
            }
        }
    }

    /// Resumes the continuation for whichever finishes first: the geocoder or the timeout.
    private final class ResumeOnce {
        var continuation: CheckedContinuation<String?, Never>?

        @discardableResult
        func finish(_ value: String?) -> Bool {
            guard let c = continuation else { return false }
            continuation = nil
            c.resume(returning: value)
            return true
        }
    }
}

/// A file URL suitable for sharing the asset's original.
enum ShareLoader {
    @concurrent
    nonisolated static func fileURL(for asset: PHAsset) async -> URL? {
        if asset.mediaType == .video {
            let opts = PHVideoRequestOptions()
            opts.isNetworkAccessAllowed = true
            opts.version = .current
            return await withCheckedContinuation { cont in
                PHImageManager.default().requestAVAsset(forVideo: asset, options: opts) { av, _, _ in
                    cont.resume(returning: (av as? AVURLAsset)?.url)
                }
            }
        }
        let opts = PHImageRequestOptions()
        opts.isNetworkAccessAllowed = true
        opts.version = .current
        let result: (Data, String)? = await withCheckedContinuation { cont in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, uti, _, _ in
                cont.resume(returning: data.map { ($0, uti ?? UTType.jpeg.identifier) })
            }
        }
        guard let (data, uti) = result else { return nil }
        let ext = UTType(uti)?.preferredFilenameExtension ?? "jpg"
        // Keep only the last path component so a crafted filename can't escape the temp directory.
        let original = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? ""
        let safe = (original as NSString).lastPathComponent
        let name = safe.isEmpty || safe == "." || safe == ".." ? "photo.\(ext)" : safe
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try? data.write(to: url)
        return url
    }
}
