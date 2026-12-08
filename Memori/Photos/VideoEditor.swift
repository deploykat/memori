import AVFoundation
import Photos
import os
import MemoriKit

/// Compress / trim / split a video and save the result as a new Photos asset next to the original.
/// Nonisolated: all of this is export work that must stay off the main actor.
nonisolated enum VideoEditor {
    private static let log = Logger(subsystem: "com.deploykat.memori", category: "edit")

    enum Quality: String, CaseIterable, Identifiable {
        case p1080 = "1080p"
        case p720 = "720p"

        var id: String { rawValue }
        var preset: String {
            switch self {
            case .p1080: AVAssetExportPresetHEVC1920x1080
            case .p720: AVAssetExportPreset1280x720 // no 720p HEVC preset exists
            }
        }
    }

    enum EditError: LocalizedError {
        case unavailable, exportFailed, notSmaller(Int64, Int64)

        var errorDescription: String? {
            switch self {
            case .unavailable: "The video isn't available on this iPhone."
            case .exportFailed: "Couldn't export the video."
            case .notSmaller(let before, let after):
                "Compressing wouldn't save space (\(ByteCountFormatter.string(fromByteCount: before, countStyle: .file)) → \(ByteCountFormatter.string(fromByteCount: after, countStyle: .file)))."
            }
        }
    }

    struct Output: Sendable {
        let newAssetIDs: [String]
        let bytesBefore: Int64
        let bytesAfter: Int64
    }

    /// Re-encodes to HEVC at the chosen size. Throws `.notSmaller` (and saves nothing) if it doesn't help.
    @concurrent
    static func compress(_ assetID: String, quality: Quality, progress: @escaping @Sendable (Double) -> Void) async throws -> Output {
        let (asset, av) = try await load(assetID) { progress($0 * downloadShare) }
        let before = await AssetSize.bytes(for: [assetID])[assetID] ?? 0
        let url = try await export(av, preset: quality.preset, timeRange: nil) { progress(downloadShare + $0 * (1 - downloadShare)) }
        let after = fileSize(url)
        guard before == 0 || after < before else {
            try? FileManager.default.removeItem(at: url)
            throw EditError.notSmaller(before, after)
        }
        let id = try await save(url, like: asset)
        return Output(newAssetIDs: [id], bytesBefore: before, bytesAfter: after)
    }

    /// Cuts out `range` without re-encoding (fast, lossless).
    @concurrent
    static func trim(_ assetID: String, range: ClosedRange<Double>, progress: @escaping @Sendable (Double) -> Void) async throws -> Output {
        let (asset, av) = try await load(assetID) { progress($0 * downloadShare) }
        let before = await AssetSize.bytes(for: [assetID])[assetID] ?? 0
        let timeRange = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
                                    end: CMTime(seconds: range.upperBound, preferredTimescale: 600))
        let url = try await export(av, preset: AVAssetExportPresetPassthrough, timeRange: timeRange) { progress(downloadShare + $0 * (1 - downloadShare)) }
        let after = fileSize(url)
        let id = try await save(url, like: asset)
        return Output(newAssetIDs: [id], bytesBefore: before, bytesAfter: after)
    }

    /// Cuts the video in two at `cut` seconds without re-encoding; both clips are saved, nothing is removed.
    @concurrent
    static func split(_ assetID: String, at cut: Double, progress: @escaping @Sendable (Double) -> Void) async throws -> Output {
        let (asset, av) = try await load(assetID) { progress($0 * downloadShare) }
        let before = await AssetSize.bytes(for: [assetID])[assetID] ?? 0
        let ranges = SplitPoint.ranges(cut: cut, duration: asset.duration)
        // Export every clip first, then save them in one change: a failure part-way leaves no stray clip.
        var urls: [URL] = []
        do {
            for (i, range) in ranges.enumerated() {
                let timeRange = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
                                            end: CMTime(seconds: range.upperBound, preferredTimescale: 600))
                let share = (1 - downloadShare) / Double(ranges.count)
                let base = downloadShare + share * Double(i)
                urls.append(try await export(av, preset: AVAssetExportPresetPassthrough, timeRange: timeRange) { progress(base + $0 * share) })
            }
        } catch {
            for url in urls { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        let after = urls.reduce(Int64(0)) { $0 + fileSize($1) }
        let ids = try await save(urls, like: asset)
        return Output(newAssetIDs: ids, bytesBefore: before, bytesAfter: after)
    }

    // MARK: - Steps

    /// Share of the progress bar for fetching the original from iCloud (instant when it's on the phone).
    private static let downloadShare = 0.3

    private static func load(_ assetID: String, progress: @escaping @Sendable (Double) -> Void) async throws -> (PHAsset, AVAsset) {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { throw EditError.unavailable }
        let opts = PHVideoRequestOptions()
        opts.isNetworkAccessAllowed = true
        opts.progressHandler = { p, _, _, _ in progress(p) }
        opts.version = .current
        opts.deliveryMode = .highQualityFormat
        let av: AVAsset? = await withCheckedContinuation { cont in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: opts) { av, _, _ in
                nonisolated(unsafe) let av = av
                cont.resume(returning: av)
            }
        }
        guard let av else { throw EditError.unavailable }
        return (asset, av)
    }

    private static func export(_ av: AVAsset, preset: String, timeRange: CMTimeRange?, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let session = AVAssetExportSession(asset: av, presetName: preset) else { throw EditError.exportFailed }
        if let timeRange { session.timeRange = timeRange }
        session.shouldOptimizeForNetworkUse = false
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("memori-\(UUID().uuidString).mov")
        // The session is only read for progress here while export runs; it's safe to share.
        let observed = SessionBox(session: session)
        log.notice("export start preset=\(preset, privacy: .public)")
        let watcher = Task {
            for await state in observed.session.states(updateInterval: 0.2) {
                if case .exporting(let p) = state { progress(p.fractionCompleted) }
            }
        }
        defer { watcher.cancel() }
        do {
            try await session.export(to: url, as: .mov)
            log.notice("export done")
        } catch {
            log.error("export failed: \(error.localizedDescription, privacy: .public)")
            throw EditError.exportFailed
        }
        progress(1)
        return url
    }

    /// Adds the file to Photos with the original's date, location and favorite flag.
    private static func save(_ url: URL, like original: PHAsset) async throws -> String {
        try await save([url], like: original)[0]
    }

    /// Adds all files to Photos in one change (all or nothing), each with the original's date, location and favorite flag.
    private static func save(_ urls: [URL], like original: PHAsset) async throws -> [String] {
        nonisolated(unsafe) var newIDs: [String] = []
        try await PHPhotoLibrary.shared().performChanges {
            for url in urls {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = true
                request.addResource(with: .video, fileURL: url, options: options)
                request.creationDate = original.creationDate
                request.location = original.location
                request.isFavorite = original.isFavorite
                if let id = request.placeholderForCreatedAsset?.localIdentifier { newIDs.append(id) }
            }
        }
        guard newIDs.count == urls.count else { throw EditError.exportFailed }
        return newIDs
    }

    private struct SessionBox: @unchecked Sendable {
        let session: AVAssetExportSession
    }

    private static func fileSize(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
    }
}
