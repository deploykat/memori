import Photos
import os
import PhotosUI
import MemoriKit
import UIKit

enum DeckSource: Hashable {
    case month(MonthKey)
    case random
    case screenshots
    case videos
    case onThisDay
    case recents
    case noPeople
    case lowQuality
    case documents
    case savedFromApps
    /// An Expert query; the ids come from `PhotoLibraryService.labIDs`.
    case lab(LabQuery)

    var mode: DeckMode {
        switch self {
        case .month: .month
        case .random: .random
        case .screenshots: .screenshots
        case .videos: .videos
        case .onThisDay: .onThisDay
        case .recents: .recents
        case .noPeople: .noPeople
        case .lowQuality: .lowQuality
        case .documents: .documents
        case .savedFromApps: .savedFromApps
        case .lab: .random
        }
    }

    /// Categories ordered by date, whose direction the user can flip from the swipe header.
    var isChronological: Bool {
        switch self {
        case .month, .screenshots, .onThisDay, .recents, .noPeople, .lowQuality, .documents, .savedFromApps: true
        case .random, .videos, .lab: false
        }
    }

    /// Stable key for per-category preferences (all months share one).
    var prefsKey: String {
        switch self {
        case .month: "month"
        case .lab: "lab"
        default: "\(mode.rawValue)"
        }
    }

    private var defaultAscending: Bool {
        switch self {
        case .month, .screenshots: true
        default: false
        }
    }

    /// Oldest-first? Remembered per category.
    var ascending: Bool {
        get { UserDefaults.standard.object(forKey: "sortAscending." + prefsKey) as? Bool ?? defaultAscending }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "sortAscending." + prefsKey) }
    }
}

@Observable
final class PhotoLibraryService: NSObject, PHPhotoLibraryChangeObserver {
    private(set) var status: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    private(set) var months: [MonthBucket] = []
    private(set) var isIndexing = false
    /// Burst shots grouped by burst; `picks` are the frames iPhone (or the user) marked as best.
    nonisolated struct BurstGroup: Identifiable, Sendable, Codable {
        let id: String
        let assetIDs: [String]
        let picks: Set<String>
    }
    private(set) var bursts: [BurstGroup] = []

    /// Per-asset sizes for the Progress tab, measured on demand in the background.
    nonisolated struct SizeIndex: Sendable, Codable {
        var bytes: [String: Int64] = [:]
        var videoIDs: [String] = []
        var screenshotIDs: [String] = []
        var total: Int64 { bytes.values.reduce(0, +) }
    }
    private(set) var sizes: SizeIndex?
    private(set) var isMeasuring = false
    private var sizesVersion = -1

    func measureSizesIfNeeded() async {
        guard hasAccess, !isMeasuring, sizesVersion != version else { return }
        isMeasuring = true
        defer { isMeasuring = false }
        let measuredAt = version
        sizes = await Perf.measure("sizes.all") { await Self.measureAll() }
        sizesVersion = measuredAt
        saveCache()
    }

    @concurrent
    private nonisolated static func measureAll() async -> SizeIndex {
        let r = PHAsset.fetchAssets(with: PHFetchOptions())
        var index = SizeIndex()
        index.bytes.reserveCapacity(r.count)
        for i in 0..<r.count {
            let a = r.object(at: i)
            let id = a.localIdentifier
            index.bytes[id] = PHAssetResource.assetResources(for: a).reduce(0) { sum, res in
                sum + ((res.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
            }
            if a.mediaType == .video { index.videoIDs.append(id) }
            if a.mediaSubtypes.contains(.photoScreenshot) { index.screenshotIDs.append(id) }
        }
        return index
    }

    /// Ids of photos from the last 30 days (for the Recents badge).
    private(set) var recentIDs: [String] = []
    /// Bumped on every library change so views can refresh.
    private(set) var version = 0

    private var isObserving = false

    override init() {
        super.init()
        observeIfAllowed()
    }

    var hasAccess: Bool { status == .authorized || status == .limited }

    func requestAccess() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        observeIfAllowed()
        version += 1 // RootView re-runs indexing + duplicate scan
    }

    /// Rebuilds month counts and decks after the Photos/Videos/Both setting changes.
    func mediaFilterChanged() {
        version += 1
    }

    /// Picks up permission changes made in Settings while the app was in the background.
    func refreshStatus() {
        let now = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard now != status else { return }
        status = now
        observeIfAllowed()
        version += 1
    }

    /// Registering before access is granted makes iOS show the permission prompt on its own.
    private func observeIfAllowed() {
        guard hasAccess, !isObserving else { return }
        watched.reset()
        PHPhotoLibrary.shared().register(self)
        isObserving = true
    }

    /// Every asset, kept only to ask PhotoKit what kind of change happened.
    private nonisolated let watched = WatchedAssets()
    private var pendingRefresh: Task<Void, Never>?

    /// Adds/removals collected since the last reindex.
    private var pendingDelta = LibraryDelta()

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        // Edits like favoriting don't add or remove photos: no need to rebuild indexes or restart scans.
        let delta = watched.delta(for: changeInstance)
        guard !delta.isEmpty else { return }
        Perf.log.notice("perf library.change")
        Task { @MainActor in
            self.pendingDelta.merge(delta)
            self.scheduleRefresh()
        }
    }

    /// Coalesces bursts of changes (e.g. a batch delete arrives as several notifications).
    private func scheduleRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            version += 1 // RootView reindexes and resumes scans
        }
    }

    /// Whether this launch has built the indexes from scratch at least once (the cache may be stale).
    private var indexedOnce = false

    private func applyIncremental(_ delta: LibraryDelta) async {
        let filter = MediaFilter.current
        let gone = Set(delta.removed)
        let added = delta.inserted.filter { filter == .both || (filter == .videos) == $0.isVideo }
        months = MonthIndex.apply(months, removed: gone, inserted: added.map { ($0.id, $0.date) })
        recentIDs = recentIDs.filter { !gone.contains($0) } + added.filter { $0.date >= Self.recentsStart }.map(\.id)

        if delta.inserted.contains(where: \.isBurst) {
            bursts = await Self.burstGroups()
        } else if !gone.isEmpty {
            bursts = bursts.compactMap { b in
                let ids = b.assetIDs.filter { !gone.contains($0) }
                return ids.count >= 2 ? BurstGroup(id: b.id, assetIDs: ids, picks: b.picks.subtracting(gone)) : nil
            }
        }

        let newIDs = delta.inserted.map(\.id)
        let measured = newIDs.isEmpty ? [:] : await AssetSize.bytes(for: newIDs)
        for id in gone { videoSizes[id] = nil }
        for a in delta.inserted where a.isVideo { videoSizes[a.id] = measured[a.id] }
        if var s = sizes {
            for id in gone { s.bytes[id] = nil }
            s.videoIDs.removeAll { gone.contains($0) }
            s.screenshotIDs.removeAll { gone.contains($0) }
            for a in delta.inserted {
                s.bytes[a.id] = measured[a.id] ?? 0
                if a.isVideo { s.videoIDs.append(a.id) }
                if a.isScreenshot { s.screenshotIDs.append(a.id) }
            }
            sizes = s
            sizesVersion = version // patched, no full re-measure needed
        }
    }

    /// Real file sizes of videos (few enough to measure on every reindex); orders Large Videos.
    private(set) var videoSizes: [String: Int64] = [:]

    func reindex() async {
        guard hasAccess, !isIndexing else { return }
        isIndexing = true
        restoreCacheIfNeeded()
        labBase = nil
        let delta = pendingDelta
        pendingDelta = LibraryDelta()
        // A few photos added/removed: patch the indexes instead of rereading the whole library.
        if !delta.needsFullRebuild, !delta.isEmpty, indexedOnce {
            await Perf.measure("index.incremental") { await applyIncremental(delta) }
            isIndexing = false
            saveCache()
            return
        }
        indexedOnce = true
        months = await Perf.measure("index.months") { await Self.buildMonthIndex() }
        recentIDs = await Perf.measure("index.recents") { await Self.recentIDs() }
        bursts = await Perf.measure("index.bursts") { await Self.burstGroups() }
        videoSizes = await Perf.measure("index.videoSizes") { await Self.measureVideos() }
        isIndexing = false
        saveCache()
    }

    // MARK: - On-disk cache (so Home and Progress show instantly on the next launch)

    private nonisolated struct Cache: Codable, Sendable {
        var filter: String
        var months: [MonthBucket]
        var recentIDs: [String]
        var bursts: [BurstGroup]
        var videoSizes: [String: Int64]
        var sizes: SizeIndex?
    }

    private nonisolated static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("library-cache.json")
    }

    private var restoredCache = false

    /// First reindex of a launch: show last session's numbers while the fresh ones are computed.
    private func restoreCacheIfNeeded() {
        guard !restoredCache else { return }
        restoredCache = true
        guard months.isEmpty,
              let data = try? Data(contentsOf: Self.cacheURL),
              let cache = try? JSONDecoder().decode(Cache.self, from: data),
              cache.filter == MediaFilter.current.rawValue else { return }
        months = cache.months
        recentIDs = cache.recentIDs
        bursts = cache.bursts
        videoSizes = cache.videoSizes
        sizes = cache.sizes // still re-measured in the background (sizesVersion stays stale)
    }

    private func saveCache() {
        let cache = Cache(filter: MediaFilter.current.rawValue, months: months, recentIDs: recentIDs,
                          bursts: bursts, videoSizes: videoSizes, sizes: sizes)
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(cache) { try? data.write(to: Self.cacheURL, options: .atomic) }
        }
    }

    @concurrent
    private nonisolated static func measureVideos() async -> [String: Int64] {
        let r = PHAsset.fetchAssets(with: .video, options: nil)
        var out: [String: Int64] = [:]
        for i in 0..<r.count {
            let a = r.object(at: i)
            out[a.localIdentifier] = PHAssetResource.assetResources(for: a).reduce(0) { sum, res in
                sum + ((res.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
            }
        }
        return out
    }

    @concurrent
    private nonisolated static func buildMonthIndex() async -> [MonthBucket] {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        opts.predicate = MediaFilter.current.predicate()
        let result = PHAsset.fetchAssets(with: opts)
        var items: [(String, Date)] = []
        items.reserveCapacity(result.count)
        for i in 0..<result.count {
            let a = result.object(at: i)
            items.append((a.localIdentifier, a.creationDate ?? .distantPast))
        }
        return MonthIndex.build(items)
    }

    @concurrent
    private nonisolated static func burstGroups() async -> [BurstGroup] {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let reps = PHAsset.fetchAssets(with: .image, options: opts) // one representative per burst
        var out: [BurstGroup] = []
        for i in 0..<reps.count {
            let rep = reps.object(at: i)
            guard rep.representsBurst, let burst = rep.burstIdentifier else { continue }
            let all = PHFetchOptions()
            all.includeAllBurstAssets = true
            all.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
            let frames = PHAsset.fetchAssets(withBurstIdentifier: burst, options: all)
            guard frames.count >= 2 else { continue }
            var ids: [String] = []
            var picks = Set<String>()
            for j in 0..<frames.count {
                let f = frames.object(at: j)
                ids.append(f.localIdentifier)
                if f.burstSelectionTypes.contains(.userPick) || f.burstSelectionTypes.contains(.autoPick) { picks.insert(f.localIdentifier) }
            }
            out.append(BurstGroup(id: burst, assetIDs: ids, picks: picks))
        }
        return out
    }

    // MARK: - Lab

    /// Per-photo basics for Lab, read once and reused until photos are added/removed or edited.
    nonisolated struct LabBase: Sendable {
        let id: String
        let date: Date
        let isVideo: Bool
        let isFavorite: Bool
        let isScreenshot: Bool
        let kinds: Set<MediaKind>
        let pixelWidth: Int
        let pixelHeight: Int
        let hasLocation: Bool
        let duration: Double
    }
    private var labBase: [LabBase]?

    /// Everything Lab can filter on, gathered off the main thread.
    func labItems(traits: [String: PeopleScanner.Trait]) async -> [LabItem] {
        if labBase == nil || watched.consumeMetadataChange() {
            labBase = await Perf.measure("lab.readLibrary") { await Self.readLabBase() }
        }
        // Free tier: Magic never sees videos.
        let base = SupporterStore.cachedHasVideos ? (labBase ?? []) : (labBase ?? []).filter { !$0.isVideo }
        return await Self.combine(base, traits: traits, sizes: sizes?.bytes ?? [:])
    }

    @concurrent
    private nonisolated static func readLabBase() async -> [LabBase] {
        let r = PHAsset.fetchAssets(with: PHFetchOptions())
        var out: [LabBase] = []
        out.reserveCapacity(r.count)
        for i in 0..<r.count {
            let a = r.object(at: i)
            out.append(LabBase(id: a.localIdentifier, date: a.creationDate ?? .distantPast, isVideo: a.mediaType == .video,
                               isFavorite: a.isFavorite, isScreenshot: a.mediaSubtypes.contains(.photoScreenshot),
                               kinds: kinds(of: a), pixelWidth: a.pixelWidth, pixelHeight: a.pixelHeight,
                               hasLocation: a.location != nil, duration: a.duration))
        }
        return out
    }

    private nonisolated static func kinds(of a: PHAsset) -> Set<MediaKind> {
        let s = a.mediaSubtypes
        var k = Set<MediaKind>()
        if s.contains(.photoLive) { k.insert(.live) }
        if s.contains(.photoDepthEffect) { k.insert(.portrait) }
        if s.contains(.photoPanorama) { k.insert(.panorama) }
        if s.contains(.photoHDR) { k.insert(.hdr) }
        if s.contains(.videoHighFrameRate) { k.insert(.sloMo) }
        if s.contains(.videoTimelapse) { k.insert(.timeLapse) }
        if s.contains(.videoCinematic) { k.insert(.cinematic) }
        if a.representsBurst { k.insert(.burst) }
        if a.hasAdjustments { k.insert(.edited) }
        return k
    }

    @concurrent
    private nonisolated static func combine(_ base: [LabBase], traits: [String: PeopleScanner.Trait], sizes: [String: Int64]) async -> [LabItem] {
        base.map { b in
            let t = traits[b.id]
            return LabItem(id: b.id, date: b.date, isVideo: b.isVideo, isFavorite: b.isFavorite, isScreenshot: b.isScreenshot,
                           bytes: sizes[b.id], faces: t?.faces, tags: t?.tags, fromCamera: t?.fromCamera,
                           kinds: b.kinds, pixelWidth: b.pixelWidth, pixelHeight: b.pixelHeight,
                           hasLocation: b.hasLocation, duration: b.duration)
        }
    }

    /// Expert's candidate ids: every filter in `query`, then limited to its album when one is set.
    func labIDs(query: LabQuery, traits: [String: PeopleScanner.Trait], reviewed: Set<String>) async -> [String] {
        let items = await labItems(traits: traits)
        let ids = Perf.measure("lab.evaluate") { LabEngine.evaluate(items, query: query, reviewed: reviewed) }
        guard let albumID = query.albumID else { return ids }
        guard let inAlbum = await Self.albumAssetIDs(albumID) else { return [] }
        return ids.filter(inAlbum.contains)
    }

    /// Local identifiers in an album; nil when the album no longer exists (Expert then has no matches).
    @concurrent
    private nonisolated static func albumAssetIDs(_ albumID: String) async -> Set<String>? {
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject
        else { return nil }
        let r = PHAsset.fetchAssets(in: album, options: nil)
        var out = Set<String>()
        out.reserveCapacity(r.count)
        r.enumerateObjects { a, _, _ in out.insert(a.localIdentifier) }
        return out
    }

    /// Every id a category covers (for Redo). Lab and Random aren't redoable.
    func ids(for source: DeckSource, analyzedIDs: [String]) -> [String] {
        switch source {
        case .random, .lab: return []
        default:
            let params = DeckParams(source: source, ascending: source.ascending, filter: .current, videoSizes: videoSizes)
            let (r, _) = Self.makeDeck(params, analyzedIDs: analyzedIDs)
            return (0..<r.count).map { r.object(at: $0).localIdentifier }
        }
    }

    /// How many photos in a date-based category haven't been reviewed yet. Fetched off the main thread.
    func unreviewedCount(for source: DeckSource, reviewed: Set<String>) async -> Int {
        let params = DeckParams(source: source, ascending: source.ascending, filter: .current, videoSizes: videoSizes)
        return await Self.countUnreviewed(params, reviewed: reviewed)
    }

    @concurrent
    private nonisolated static func countUnreviewed(_ p: DeckParams, reviewed: Set<String>) async -> Int {
        let (fetch, _) = makeDeck(p, analyzedIDs: [])
        var n = 0
        for i in 0..<fetch.count where !reviewed.contains(fetch.object(at: i).localIdentifier) { n += 1 }
        return n
    }

    nonisolated static var recentsStart: Date { Calendar.current.date(byAdding: .day, value: -30, to: .now)! }

    @concurrent
    private nonisolated static func recentIDs() async -> [String] {
        let opts = PHFetchOptions()
        opts.predicate = MediaFilter.current.predicate(and: NSPredicate(format: "creationDate >= %@", recentsStart as NSDate))
        let r = PHAsset.fetchAssets(with: opts)
        return (0..<r.count).map { r.object(at: $0).localIdentifier }
    }

    // MARK: - Decks

    /// A deck's photos plus its first unreviewed cards. Built off the main thread: fetching and skipping
    /// past already-reviewed photos can take a while in big, mostly-cleared categories.
    struct PreparedDeck: @unchecked Sendable {
        var fetch: PHFetchResult<PHAsset>
        var queue: DeckQueue
        var first: [PHAsset]
    }

    func prepareDeck(for source: DeckSource, analyzedIDs: [String] = [], reviewed: Set<String>, count: Int) async -> PreparedDeck {
        let params = DeckParams(source: source, ascending: source.ascending, filter: .current, videoSizes: videoSizes)
        return await Perf.measure("deck.fetch") { await Self.buildDeck(params, analyzedIDs: analyzedIDs, reviewed: reviewed, count: count) }
    }

    /// Main-actor values the background build needs.
    private struct DeckParams: Sendable {
        let source: DeckSource
        let ascending: Bool
        let filter: MediaFilter
        let videoSizes: [String: Int64]
    }

    @concurrent
    private nonisolated static func buildDeck(_ p: DeckParams, analyzedIDs: [String], reviewed: Set<String>, count: Int) async -> PreparedDeck {
        var (fetch, queue) = makeDeck(p, analyzedIDs: analyzedIDs)
        let entries = queue.next(count, id: { fetch.object(at: $0).localIdentifier }, skip: { reviewed.contains($0) })
        return PreparedDeck(fetch: fetch, queue: queue, first: entries.map { fetch.object(at: $0.index) })
    }

    /// Fetch result plus visiting order for a deck.
    /// `analyzedIDs` come from the background photo analysis; used for the analysis-based categories.
    private nonisolated static func makeDeck(_ p: DeckParams, analyzedIDs: [String]) -> (PHFetchResult<PHAsset>, DeckQueue) {
        let source = p.source
        let opts = PHFetchOptions()
        switch source {
        case .month(let key):
            let cal = Calendar.current
            let start = cal.date(from: DateComponents(year: key.year, month: key.month))!
            let end = cal.date(byAdding: .month, value: 1, to: start)!
            opts.predicate = p.filter.predicate(and: NSPredicate(format: "creationDate >= %@ AND creationDate < %@", start as NSDate, end as NSDate))
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: p.ascending)]
            let r = PHAsset.fetchAssets(with: opts)
            return (r, DeckQueue(count: r.count))

        case .random:
            opts.predicate = p.filter.predicate()
            let r = PHAsset.fetchAssets(with: opts)
            return (r, DeckQueue.shuffled(count: r.count))

        case .screenshots:
            // The system Screenshots smart album; a bitwise mediaSubtypes predicate isn't reliable.
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: p.ascending)]
            guard let album = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumScreenshots, options: nil).firstObject else {
                let empty = PHAsset.fetchAssets(withLocalIdentifiers: [], options: nil)
                return (empty, DeckQueue(count: 0))
            }
            let r = PHAsset.fetchAssets(in: album, options: opts)
            return (r, DeckQueue(count: r.count))

        case .videos:
            // Free tier never gets a video deck (a deck already open when the pack is refunded ends empty).
            guard SupporterStore.cachedHasVideos else {
                return (PHAsset.fetchAssets(withLocalIdentifiers: [], options: nil), DeckQueue(count: 0))
            }
            let r = PHAsset.fetchAssets(with: .video, options: opts)
            // Biggest file first; duration × pixels stands in until sizes are measured.
            var weights: [(Int, Double)] = []
            weights.reserveCapacity(r.count)
            for i in 0..<r.count {
                let a = r.object(at: i)
                let measured = p.videoSizes[a.localIdentifier].map(Double.init)
                weights.append((i, measured ?? a.duration * Double(a.pixelWidth * a.pixelHeight) / 8))
            }
            weights.sort { $0.1 > $1.1 }
            return (r, DeckQueue(order: weights.map(\.0)))

        case .noPeople, .lowQuality, .documents, .savedFromApps:
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: p.ascending)]
            let r = PHAsset.fetchAssets(withLocalIdentifiers: analyzedIDs, options: opts)
            return (r, DeckQueue(count: r.count))

        case .lab:
            // Keep Lab's own order (it may be by size or random).
            let r = PHAsset.fetchAssets(withLocalIdentifiers: analyzedIDs, options: nil)
            var index: [String: Int] = [:]
            for i in 0..<r.count { index[r.object(at: i).localIdentifier] = i }
            return (r, DeckQueue(order: analyzedIDs.compactMap { index[$0] }))

        case .recents:
            opts.predicate = p.filter.predicate(and: NSPredicate(format: "creationDate >= %@", Self.recentsStart as NSDate))
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: p.ascending)]
            let r = PHAsset.fetchAssets(with: opts)
            return (r, DeckQueue(count: r.count))

        case .onThisDay:
            let cal = Calendar.current
            let today = cal.dateComponents([.year, .month, .day], from: .now)
            var preds: [NSPredicate] = []
            for year in 1990..<today.year! {
                guard let start = cal.date(from: DateComponents(year: year, month: today.month, day: today.day)),
                      cal.component(.day, from: start) == today.day, // skip Feb 29 in non-leap years
                      let end = cal.date(byAdding: .day, value: 1, to: start) else { continue }
                preds.append(NSPredicate(format: "creationDate >= %@ AND creationDate < %@", start as NSDate, end as NSDate))
            }
            opts.predicate = p.filter.predicate(and: NSCompoundPredicate(orPredicateWithSubpredicates: preds))
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: p.ascending)]
            let r = PHAsset.fetchAssets(with: opts)
            return (r, DeckQueue(count: r.count))
        }
    }

    // MARK: - Deletion

    enum DeleteOutcome {
        case deleted, cancelled
    }

    func delete(ids: [String]) async throws -> DeleteOutcome {
        do {
            try await Self.performDelete(ids)
            return .deleted
        } catch let error as NSError where error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.userCancelled.rawValue {
            return .cancelled
        }
    }

    /// Nonisolated so the change block isn't tied to the main actor (Photos runs it on its own queue).
    @concurrent
    private nonisolated static func performDelete(_ ids: [String]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil))
        }
    }

    @concurrent
    nonisolated static func setFavorite(_ id: String, _ value: Bool) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return }
            PHAssetChangeRequest(for: asset).isFavorite = value
        }
    }

    /// Moves the asset into (or out of) the Hidden album in Photos. Nothing is deleted.
    /// Takes the PHAsset the deck already holds: once hidden, apps can't fetch it again (iOS locks the
    /// Hidden album), so unhide must reuse the object from before the hide.
    @concurrent
    nonisolated static func setHidden(_ asset: PHAsset, _ value: Bool) async throws {
        nonisolated(unsafe) let asset = asset
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest(for: asset).isHidden = value
        }
        Logger(subsystem: "com.deploykat.memori", category: "hide").notice("setHidden \(value, privacy: .public) done")
    }

    @concurrent
    nonisolated static func add(_ id: String, toAlbum albumID: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
                  let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject
            else { return }
            PHAssetCollectionChangeRequest(for: album)?.addAssets([asset] as NSArray)
        }
    }

    @concurrent
    nonisolated static func remove(_ id: String, fromAlbum albumID: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
                  let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject
            else { return }
            PHAssetCollectionChangeRequest(for: album)?.removeAssets([asset] as NSArray)
        }
    }

    enum AlbumError: Error { case notCreated }

    /// Makes a new regular album in Photos and returns it.
    @concurrent
    nonisolated static func createAlbum(named title: String) async throws -> Album {
        nonisolated(unsafe) var newID: String?
        try await PHPhotoLibrary.shared().performChanges {
            newID = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                .placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let newID else { throw AlbumError.notCreated }
        return Album(id: newID, title: title)
    }

    #if DEBUG
    /// UI tests: `-debugSeedAlbum "<name>"` makes sure an (empty when new) album with that name exists.
    @concurrent
    nonisolated static func seedAlbumIfMissing(named title: String) async {
        let r = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        for i in 0..<r.count where r.object(at: i).localizedTitle == title { return }
        _ = try? await createAlbum(named: title)
    }

    /// UI tests read each picker row's photo count through its accessibility value.
    nonisolated static func assetCount(inAlbum albumID: String) -> Int {
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject
        else { return 0 }
        return PHAsset.fetchAssets(in: album, options: nil).count
    }
    #endif

    nonisolated struct Album: Identifiable, Hashable, Sendable {
        let id: String
        let title: String
    }

    func userAlbums() -> [Album] {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "debugNoUserAlbums") { return [] }
        #endif
        let r = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        return (0..<r.count).map { r.object(at: $0) }
            .filter { $0.canPerform(.addContent) }
            .map { Album(id: $0.localIdentifier, title: $0.localizedTitle ?? "—") }
    }

    func existingIDs(among ids: [String]) -> Set<String> {
        let r = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var out = Set<String>()
        for i in 0..<r.count { out.insert(r.object(at: i).localIdentifier) }
        return out
    }

    func presentLimitedPicker() {
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: root)
    }
}

/// Thread-safe holder for a fetch of all assets, used to classify PHChange notifications.
/// What changed in the library since the last look.
nonisolated struct LibraryDelta: Sendable {
    struct Inserted: Sendable {
        let id: String
        let date: Date
        let isVideo: Bool
        let isScreenshot: Bool
        let isBurst: Bool
    }
    var removed: [String] = []
    var inserted: [Inserted] = []
    /// PhotoKit couldn't describe the change; rebuild everything.
    var needsFullRebuild = false

    var isEmpty: Bool { removed.isEmpty && inserted.isEmpty && !needsFullRebuild }

    mutating func merge(_ other: LibraryDelta) {
        let gone = Set(other.removed)
        inserted.removeAll { gone.contains($0.id) }
        removed += other.removed
        inserted += other.inserted
        needsFullRebuild = needsFullRebuild || other.needsFullRebuild
    }
}

/// Thread-safe holder for a fetch of all assets, used to classify PHChange notifications.
nonisolated final class WatchedAssets: @unchecked Sendable {
    private let lock = NSLock()
    private var result: PHFetchResult<PHAsset>?
    /// Set when photo details (e.g. favorite) changed without adding/removing photos.
    private var metadataChanged = false

    func reset() {
        let all = PHAsset.fetchAssets(with: nil)
        lock.withLock { result = all }
    }

    /// Photos added/removed by this change (empty if it only edited existing photos).
    func delta(for change: PHChange) -> LibraryDelta {
        lock.withLock {
            guard let current = result else { return LibraryDelta(needsFullRebuild: true) }
            guard let details = change.changeDetails(for: current) else { return LibraryDelta() }
            result = details.fetchResultAfterChanges
            guard details.hasIncrementalChanges else { return LibraryDelta(needsFullRebuild: true) }
            if !details.changedObjects.isEmpty { metadataChanged = true }
            return LibraryDelta(
                removed: details.removedObjects.map(\.localIdentifier),
                inserted: details.insertedObjects.map {
                    .init(id: $0.localIdentifier, date: $0.creationDate ?? .distantPast, isVideo: $0.mediaType == .video,
                          isScreenshot: $0.mediaSubtypes.contains(.photoScreenshot), isBurst: $0.representsBurst)
                }
            )
        }
    }

    /// True once after any metadata-only change (consumed by the Lab cache).
    func consumeMetadataChange() -> Bool {
        lock.withLock {
            defer { metadataChanged = false }
            return metadataChanged
        }
    }
}
