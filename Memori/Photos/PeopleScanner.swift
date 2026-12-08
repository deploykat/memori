import CoreML
import ImageIO
import Photos
import SwiftData
import MemoriKit
import UIKit
import Vision
import os

/// The one background pass over the library, newest first and resumable by photo id.
/// Each photo's thumbnail is loaded once and used for: people (faces/bodies), an aesthetics score
/// (blurry / low quality), documents & content labels, camera EXIF (saved from other apps), and
/// a feature print to find near-duplicates (within a minute) and Similar shots (within a few minutes).
@Observable
final class PeopleScanner {
    private let context: ModelContext
    private let duplicates: DuplicateScanner
    /// Analysis finished; may still need the duplicate / similar comparison.
    private var analysed: Set<String> = []
    private var dupChecked: Set<String> = []
    private var similarChecked: Set<String> = []
    /// Category membership, newest first.
    private(set) var noPeopleIDs: [String] = []
    private(set) var lowQualityIDs: [String] = []
    private(set) var documentIDs: [String] = []
    private(set) var savedIDs: [String] = []
    private(set) var isScanning = false
    private(set) var progress = PeopleScanProgress(total: 0)

    /// Per-photo facts for Lab filters.
    struct Trait: Sendable {
        var faces: Int
        var tags: Set<ContentTag>
        var fromCamera: Bool?
    }
    private(set) var traits: [String: Trait] = [:]

    private static let chunkSize = 40
    /// Photos processed at once within a chunk.
    private nonisolated static let workers = 3
    private nonisolated static let log = Logger(subsystem: "com.deploykat.memori", category: "analysis")

    private let container: ModelContainer
    private var restored = false

    init(context: ModelContext, duplicates: DuplicateScanner) {
        self.context = context
        self.container = context.container
        self.duplicates = duplicates
    }

    /// Loads earlier results on a background context (tens of thousands of rows on big libraries),
    /// so launch isn't blocked. Called before the first scan.
    func restore() async {
        guard !restored else { return }
        restored = true
        let saved = await Perf.measure("load.analysis") { await Self.loadSaved(container) }
        analysed = saved.analysed
        dupChecked = saved.dupChecked
        similarChecked = saved.similarChecked
        noPeopleIDs = saved.noPeople
        lowQualityIDs = saved.lowQuality
        documentIDs = saved.documents
        savedIDs = saved.saved
        traits = saved.traits
    }

    private struct Saved: Sendable {
        var analysed = Set<String>()
        var dupChecked = Set<String>()
        var similarChecked = Set<String>()
        var noPeople: [String] = []
        var lowQuality: [String] = []
        var documents: [String] = []
        var saved: [String] = []
        var traits: [String: Trait] = [:]
    }

    @concurrent
    private nonisolated static func loadSaved(_ container: ModelContainer) async -> Saved {
        let context = ModelContext(container)
        let rows = (try? context.fetch(FetchDescriptor<PeopleScanResult>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        var out = Saved()
        for row in rows {
            if row.dupChecked { out.dupChecked.insert(row.assetID) }
            if row.similarChecked { out.similarChecked.insert(row.assetID) }
            if row.isScreenshot { out.analysed.insert(row.assetID); continue }
            // Rows from before the quality/EXIF/label analysis existed get analysed again.
            guard row.quality != nil, row.labels != nil else { continue }
            out.analysed.insert(row.assetID)
            out.traits[row.assetID] = Trait(faces: row.faceCount ?? 0, tags: ContentTag.tags(fromLabels: Self.split(row.labels)), fromCamera: row.fromCamera)
            if !row.hasPeople { out.noPeople.append(row.assetID) }
            let traits = PhotoTraits(quality: row.quality, isUtility: row.isUtility, fromCamera: row.fromCamera)
            if traits.isLowQuality { out.lowQuality.append(row.assetID) }
            if traits.isDocument { out.documents.append(row.assetID) }
            if traits.isSavedFromApp { out.saved.append(row.assetID) }
        }
        return out
    }

    /// True once a full pass has finished (even on an empty library). Until then the UI shows "Scanning".
    private(set) var isComplete = false

    func ids(for source: DeckSource) -> [String] {
        switch source {
        case .noPeople: noPeopleIDs
        case .lowQuality: lowQualityIDs
        case .documents: documentIDs
        case .savedFromApps: savedIDs
        default: []
        }
    }

    private func add(_ row: PeopleScanResult) {
        if !row.hasPeople { noPeopleIDs.append(row.assetID) }
        let traits = PhotoTraits(quality: row.quality, isUtility: row.isUtility, fromCamera: row.fromCamera)
        if traits.isLowQuality { lowQualityIDs.append(row.assetID) }
        if traits.isDocument { documentIDs.append(row.assetID) }
        if traits.isSavedFromApp { savedIDs.append(row.assetID) }
    }

    func scan() async {
        await restore()
        guard !isScanning else { return }
        isScanning = true
        duplicates.isScanning = true
        defer { isScanning = false; duplicates.isScanning = false }

        let plan = await Self.plan(analysed: analysed, dupChecked: dupChecked, similarChecked: similarChecked,
                                   legacyDupCutoff: duplicates.legacyScannedThrough)
        progress = PeopleScanProgress(total: plan.timeline.count, scanned: plan.timeline.count - plan.jobs.count)
        duplicates.progress = progress.fraction
        // The analysis categories are done once no job left needs analysing; the rest only compares photos
        // (e.g. the Similar pass over an already analysed library), which shouldn't bring back their scan rings.
        let lastAnalyze = plan.jobs.lastIndex(where: \.analyze) ?? -1
        if lastAnalyze < 0 { isComplete = true }
        var index = 0
        while index < plan.jobs.count, !Task.isCancelled, ScanGate.isAllowedNow {
            let chunk = Array(plan.jobs[index..<min(index + Self.chunkSize, plan.jobs.count)])
            let out = await Perf.measure("scan.analysis.chunk\(chunk.count)") { await Self.process(chunk, timeline: plan.timeline) }
            duplicates.merge(out.groups)
            duplicates.mergeSimilar(out.similarGroups)
            save(out.results, chunk: chunk, timeline: plan.timeline)
            progress.record(chunk.map { plan.timeline[$0.index].id }, withoutPeople: out.results.filter { $0.analysis?.hasPeople == false }.map(\.id))
            duplicates.progress = progress.fraction
            try? context.save()
            index += chunk.count
            if index > lastAnalyze { isComplete = true }
        }
        if index >= plan.jobs.count { isComplete = true }
    }

    /// Writes rows for a processed chunk; photos that only needed the duplicate check keep their analysis.
    private func save(_ results: [Result], chunk: [Job], timeline: [Entry]) {
        let ids = results.map(\.id)
        let existing = (try? context.fetch(FetchDescriptor<PeopleScanResult>(predicate: #Predicate { ids.contains($0.assetID) }))) ?? []
        var rows = Dictionary(existing.map { ($0.assetID, $0) }, uniquingKeysWith: { a, _ in a })
        for r in results {
            let row = rows[r.id] ?? {
                let new = PeopleScanResult(assetID: r.id, hasPeople: true, date: r.date)
                context.insert(new)
                rows[r.id] = new
                return new
            }()
            if r.dupChecked { row.dupChecked = true; dupChecked.insert(r.id) }
            if r.similarChecked { row.similarChecked = true; similarChecked.insert(r.id) }
            if r.isScreenshot {
                row.isScreenshot = true
                analysed.insert(r.id)
            } else if let a = r.analysis {
                row.hasPeople = a.hasPeople
                row.quality = a.quality
                row.isUtility = a.isUtility
                row.fromCamera = a.fromCamera
                row.faceCount = a.faces
                row.labels = a.labels.joined(separator: ",")
                traits[r.id] = Trait(faces: a.faces, tags: ContentTag.tags(fromLabels: a.labels), fromCamera: a.fromCamera)
                analysed.insert(r.id)
                // Chunks go newest → oldest, so appending keeps the lists newest-first.
                add(row)
            }
        }
    }

    // MARK: - Background work

    /// Every image in date order (oldest first), so duplicate neighbours are found by index.
    struct Entry: Sendable {
        let id: String
        let date: Date
        let pixelWidth: Int
        let pixelHeight: Int
        let isScreenshot: Bool
    }

    struct Job: Sendable {
        let index: Int
        let analyze: Bool
        let dup: Bool
        let similar: Bool
    }

    struct Plan: Sendable {
        var timeline: [Entry]
        /// Newest first.
        var jobs: [Job]
    }

    @concurrent
    private nonisolated static func plan(analysed: Set<String>, dupChecked: Set<String>, similarChecked: Set<String>,
                                         legacyDupCutoff: Date?) async -> Plan {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let r = PHAsset.fetchAssets(with: .image, options: opts)
        var timeline: [Entry] = []
        timeline.reserveCapacity(r.count)
        for i in 0..<r.count {
            let a = r.object(at: i)
            // Screenshots have their own category; checked here because a bitwise
            // mediaSubtypes predicate isn't reliable in PhotoKit.
            timeline.append(Entry(id: a.localIdentifier, date: a.creationDate ?? .distantPast,
                                  pixelWidth: a.pixelWidth, pixelHeight: a.pixelHeight,
                                  isScreenshot: a.mediaSubtypes.contains(.photoScreenshot)))
        }
        var jobs: [Job] = []
        for i in timeline.indices.reversed() {
            let e = timeline[i]
            let analyze = !e.isScreenshot && !analysed.contains(e.id)
            // The old cursor scan already compared photos up to its date — unless a photo is new to us
            // (no analysis yet), which catches photos imported later with an older date.
            let coveredByLegacy = legacyDupCutoff.map { e.date <= $0 && (analysed.contains(e.id) || e.isScreenshot) } ?? false
            let dup = !dupChecked.contains(e.id) && !coveredByLegacy
            let similar = !e.isScreenshot && !similarChecked.contains(e.id)
            if analyze || dup || similar { jobs.append(Job(index: i, analyze: analyze, dup: dup, similar: similar)) }
        }
        #if DEBUG
        log.notice("queue \(jobs.count) of \(timeline.count) images")
        #endif
        return Plan(timeline: timeline, jobs: jobs)
    }

    struct Analysis: Sendable {
        let hasPeople: Bool
        let quality: Double
        let isUtility: Bool
        let fromCamera: Bool?
        let faces: Int
        let labels: [String]
    }

    struct Result: Sendable {
        let id: String
        let date: Date
        let isScreenshot: Bool
        let analysis: Analysis?
        let dupChecked: Bool
        let similarChecked: Bool
    }

    struct ChunkOutput: Sendable {
        var results: [Result]
        var groups: [(ids: [String], firstDate: Date)]
        var similarGroups: [(ids: [String], firstDate: Date)]
    }

    private nonisolated final class PrintBox: @unchecked Sendable {
        let print: VNFeaturePrintObservation?
        init(_ print: VNFeaturePrintObservation?) { self.print = print }
    }

    private struct Work: Sendable {
        let index: Int
        let analyze: Bool
        let print: Bool
    }

    @concurrent
    private nonisolated static func process(_ chunk: [Job], timeline: [Entry]) async -> ChunkOutput {
        let window = chunk.contains(where: \.similar) ? max(SimilarGrouper.window, DuplicateGrouper.window) : DuplicateGrouper.window
        // Duplicate / Similar candidates: each photo to check plus its time-neighbours on either side.
        var neighbourhood = Set<Int>()
        for job in chunk where job.dup || job.similar {
            neighbourhood.insert(job.index)
            var j = job.index - 1
            while j >= 0, timeline[job.index].date.timeIntervalSince(timeline[j].date) <= window { neighbourhood.insert(j); j -= 1 }
            j = job.index + 1
            while j < timeline.count, timeline[j].date.timeIntervalSince(timeline[job.index].date) <= window { neighbourhood.insert(j); j += 1 }
        }
        let near = neighbourhood.sorted()
        // Lone photos can't be near-duplicates, so only photos with a neighbour get a feature print.
        var needsPrint = Set<Int>()
        for (a, b) in zip(near, near.dropFirst()) where timeline[b].date.timeIntervalSince(timeline[a].date) <= window {
            needsPrint.insert(a); needsPrint.insert(b)
        }

        var work: [Int: Work] = [:]
        for job in chunk where job.analyze { work[job.index] = Work(index: job.index, analyze: true, print: needsPrint.contains(job.index)) }
        for i in needsPrint where work[i] == nil { work[i] = Work(index: i, analyze: false, print: true) }

        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: work.keys.map { timeline[$0].id }, options: nil)
        var byID: [String: PHAsset] = [:]
        fetched.enumerateObjects { a, _, _ in byID[a.localIdentifier] = a }
        nonisolated(unsafe) let assets = byID

        var analyses: [Int: Analysis] = [:]
        var prints: [Int: VNFeaturePrintObservation] = [:]
        await withTaskGroup(of: (Int, Analysis?, PrintBox).self) { group in
            var pending = work.values.sorted { $0.index > $1.index }.makeIterator()
            func next() -> Bool {
                guard let w = pending.next() else { return false }
                let asset = assets[timeline[w.index].id]
                group.addTask {
                    guard let asset else { return (w.index, nil, PrintBox(nil)) }
                    return await examine(asset, w)
                }
                return true
            }
            for _ in 0..<workers where next() {}
            while let (i, analysis, box) = await group.next() {
                if let analysis { analyses[i] = analysis }
                if let p = box.print { prints[i] = p }
                _ = next()
            }
        }

        func item(_ i: Int) -> DuplicateGrouper.Item {
            DuplicateGrouper.Item(id: timeline[i].id, date: timeline[i].date, pixelWidth: timeline[i].pixelWidth, pixelHeight: timeline[i].pixelHeight)
        }
        func distance(_ a: Int, _ b: Int) -> Float? {
            guard let a = prints[a], let b = prints[b] else { return nil }
            var d: Float = 0
            return (try? a.computeDistance(&d, to: b)) != nil ? d : nil
        }
        let items = near.map(item)
        let checked = Set(chunk.filter(\.dup).map { timeline[$0.index].id })
        let groups = DuplicateGrouper.group(items) { distance(near[$0], near[$1]) }
        // Keep groups that involve a newly checked photo; the rest were found before (and may be resolved).
        .filter { !checked.isDisjoint(with: $0) }

        // Similar skips screenshots: a run of chat screenshots looks alike but isn't the same moment.
        let shots = near.filter { !timeline[$0].isScreenshot }
        let similarChecked = Set(chunk.filter(\.similar).map { timeline[$0.index].id })
        let similarGroups = SimilarGrouper.group(shots.map(item)) { distance(shots[$0], shots[$1]) }
            .filter { !similarChecked.isDisjoint(with: $0) }
        // Debug-level (not stored unless streamed in Console), kept in Release to tune the threshold on a real library.
        for (a, b) in zip(shots, shots.dropFirst()) where similarChecked.contains(timeline[b].id) {
            if let d = distance(a, b) { log.debug("similar distance \(d, format: .fixed(precision: 3)) \(timeline[a].id, privacy: .public) \(timeline[b].id, privacy: .public)") }
        }
        let dates = Dictionary(items.map { ($0.id, $0.date) }, uniquingKeysWith: { a, _ in a })

        let results = chunk.map { job in
            let e = timeline[job.index]
            // Unreadable photos (iCloud-only) are treated as "has people, fine quality" so they stay out of
            // every category rather than being guessed into one.
            let analysis = job.analyze ? (analyses[job.index] ?? Analysis(hasPeople: true, quality: 1, isUtility: false, fromCamera: nil, faces: 0, labels: [])) : nil
            return Result(id: e.id, date: e.date, isScreenshot: e.isScreenshot, analysis: analysis,
                          dupChecked: job.dup, similarChecked: job.similar)
        }
        let similarDates = Dictionary(shots.map { (timeline[$0].id, timeline[$0].date) }, uniquingKeysWith: { a, _ in a })
        return ChunkOutput(results: results, groups: groups.map { ($0, dates[$0[0]] ?? .distantPast) },
                           similarGroups: similarGroups.map { ($0, similarDates[$0[0]] ?? .distantPast) })
    }

    /// Loads one thumbnail and runs whatever this photo needs on it.
    private nonisolated static func examine(_ asset: PHAsset, _ w: Work) async -> (Int, Analysis?, PrintBox) {
        guard let cg = thumbnail(asset, side: w.analyze ? 512 : 256) else {
            log.error("no image for \(asset.localIdentifier, privacy: .public)")
            return (w.index, nil, PrintBox(nil))
        }
        var analysis: Analysis?
        if w.analyze, let v = visionTraits(cg) {
            analysis = Analysis(hasPeople: v.hasPeople, quality: v.quality, isUtility: v.isUtility,
                                fromCamera: await hasCameraEXIF(asset), faces: v.faces, labels: v.labels)
        }
        // Feature prints are compared against a threshold tuned at 256 px; distances shrink at larger sizes.
        let print = w.print ? featurePrint(cg.width > 256 || cg.height > 256 ? downscale(cg, to: 256) ?? cg : cg) : nil
        return (w.index, analysis, PrintBox(print))
    }

    private nonisolated static func split(_ labels: String?) -> [String] {
        (labels ?? "").split(separator: ",").map(String.init)
    }

    private nonisolated static func thumbnail(_ asset: PHAsset, side: CGFloat) -> CGImage? {
        let opts = PHImageRequestOptions()
        opts.isSynchronous = true
        opts.deliveryMode = .highQualityFormat
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = false // iCloud-only photos fall back to exact matching / "unknown"
        var cg: CGImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: opts) { image, _ in
            cg = image?.cgImage
        }
        return cg
    }

    private nonisolated static func downscale(_ image: CGImage, to side: Int) -> CGImage? {
        let scale = Double(side) / Double(max(image.width, image.height))
        let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    private nonisolated static func useCPUInSimulator(_ requests: [VNRequest]) {
        #if targetEnvironment(simulator)
        // The simulator has no Neural Engine; run Vision on the CPU.
        for request in requests {
            if let cpu = try? request.supportedComputeStageDevices[.main]?.first(where: { if case .cpu = $0 { true } else { false } }) {
                request.setComputeDevice(cpu, for: .main)
            }
        }
        #endif
    }

    private nonisolated static func featurePrint(_ cg: CGImage) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        useCPUInSimulator([request])
        try? VNImageRequestHandler(cgImage: cg).perform([request])
        return request.results?.first
    }

    /// People + aesthetics + labels from the 512 px thumbnail; nil if Vision fails.
    private nonisolated static func visionTraits(_ cg: CGImage) -> (hasPeople: Bool, quality: Double, isUtility: Bool, faces: Int, labels: [String])? {
        let faces = VNDetectFaceRectanglesRequest()
        let humans = VNDetectHumanRectanglesRequest()
        humans.upperBodyOnly = false
        useCPUInSimulator([faces, humans])
        let handler = VNImageRequestHandler(cgImage: cg)
        do {
            try handler.perform([faces, humans])
        } catch {
            log.error("vision failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        func detections(_ obs: [VNDetectedObjectObservation]?) -> [PeopleClassifier.Detection] {
            (obs ?? []).map { .init(confidence: $0.confidence, area: Double($0.boundingBox.width * $0.boundingBox.height)) }
        }
        let faceDetections = detections(faces.results)
        let people = PeopleClassifier.hasPeople(faces: faceDetections, humans: detections(humans.results))
        let faceCount = faceDetections.count { $0.confidence >= PeopleClassifier.minFaceConfidence && $0.area >= PeopleClassifier.minArea }

        // Content labels (pets, food, …) for Lab; separate pass so a failure can't hide the people result.
        #if targetEnvironment(simulator)
        // The classifier doesn't really run in the simulator: it labels every image "outdoor, night_sky, sky".
        let labels: [String] = []
        #else
        let classify = VNClassifyImageRequest()
        let labels: [String] = (try? handler.perform([classify])) != nil
            ? (classify.results ?? []).filter { $0.confidence >= 0.3 }.prefix(10).map(\.identifier)
            : []
        #endif

        // Aesthetics runs separately so a failure here can't hide the people result.
        #if targetEnvironment(simulator)
        // The aesthetics model doesn't run in the simulator (it returns the same score for every image),
        // so treat every photo as fine there. Real devices use the Neural Engine.
        return (people, 1.0, false, faceCount, labels)
        #else
        let aesthetics = VNCalculateImageAestheticsScoresRequest()
        guard (try? handler.perform([aesthetics])) != nil, let score = aesthetics.results?.first else {
            return (people, 1.0, false, faceCount, labels)
        }
        return (people, Double(score.overallScore), score.isUtility, faceCount, labels)
        #endif
    }

    /// Reads just the start of the original file (where EXIF lives) and checks for a camera make/model.
    /// nil = couldn't tell (e.g. original only in iCloud).
    private nonisolated static func hasCameraEXIF(_ asset: PHAsset) async -> Bool? {
        guard let resource = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .photo || $0.type == .fullSizePhoto }) else { return nil }
        let opts = PHAssetResourceRequestOptions()
        opts.isNetworkAccessAllowed = false
        let head: Data? = await withCheckedContinuation { cont in
            let collected = DataBox()
            let manager = PHAssetResourceManager.default()
            var requestID: PHAssetResourceDataRequestID = 0
            requestID = manager.requestData(for: resource, options: opts) { chunk in
                collected.append(chunk)
                if collected.count >= 512 * 1024 { manager.cancelDataRequest(requestID) }
            } completionHandler: { _ in
                cont.resume(returning: collected.count > 0 ? collected.data : nil)
            }
        }
        guard let head else { return nil }
        let source = CGImageSourceCreateIncremental(nil)
        CGImageSourceUpdateData(source, head as CFData, false)
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return false }
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        return tiff?[kCGImagePropertyTIFFModel] != nil || tiff?[kCGImagePropertyTIFFMake] != nil
            || exif?[kCGImagePropertyExifLensModel] != nil
    }

    /// Accumulates streamed bytes from Photos' callback queue.
    private nonisolated final class DataBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = Data()
        var data: Data { lock.withLock { storage } }
        var count: Int { lock.withLock { storage.count } }
        func append(_ chunk: Data) { lock.withLock { storage.append(chunk) } }
    }
}
