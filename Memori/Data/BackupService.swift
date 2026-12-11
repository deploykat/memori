import Foundation
import Photos
import SwiftData
import MemoriKit
import UIKit

/// Writes a JSON backup into a user-chosen folder (e.g. in iCloud Drive) and restores from one.
/// Uses a security-scoped bookmark instead of an iCloud database, so it works with a free Apple ID.
@Observable
final class BackupService {
    private let context: ModelContext
    /// History tab, backed up with iCloud Photos ids and merged back on restore.
    var history: HistoryStore?
    private let defaults = UserDefaults.standard

    private(set) var folderName: String?
    private(set) var lastBackup: Date?
    private(set) var isWorking = false
    var lastError: String?

    var autoEnabled: Bool {
        didSet { defaults.set(autoEnabled, forKey: Keys.auto) }
    }

    private enum Keys {
        static let folder = "backup.folderBookmark"
        static let folderName = "backup.folderName"
        static let last = "backup.last"
        static let auto = "backup.auto"
    }

    init(context: ModelContext) {
        self.context = context
        folderName = defaults.string(forKey: Keys.folderName)
        lastBackup = defaults.object(forKey: Keys.last) as? Date
        autoEnabled = defaults.bool(forKey: Keys.auto)
    }

    var hasFolder: Bool { defaults.data(forKey: Keys.folder) != nil }

    /// The backup file inside the chosen folder.
    /// Restore lookup: the current file name first, then any legacy (pre-Memori) name that exists in the folder.
    var backupFileURL: URL? {
        guard let folder = resolveFolder() else { return nil }
        let names = [BackupSnapshot.fileName] + BackupSnapshot.legacyFileNames
        let found = names.map { folder.appendingPathComponent($0) }.first { FileManager.default.fileExists(atPath: $0.path) }
        return found ?? folder.appendingPathComponent(BackupSnapshot.fileName)
    }

    // MARK: - Folder

    static let folderTitle = "Memori Backup"

    /// Bookmarks a "Memori Backup" folder inside the picked location (creating it), so the user only
    /// has to point at iCloud Drive once.
    func setFolder(_ picked: URL, createSubfolder: Bool = true) {
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        do {
            var url = picked
            if createSubfolder, picked.lastPathComponent != Self.folderTitle {
                url = picked.appendingPathComponent(Self.folderTitle, isDirectory: true)
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            }
            let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(data, forKey: Keys.folder)
            defaults.set(url.lastPathComponent, forKey: Keys.folderName)
            folderName = url.lastPathComponent
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Folder names made by earlier versions.
    static let legacyFolderTitles = ["Nuke Backup"]

    /// Renames a pre-Memori "Nuke Backup" folder to "Memori Backup" in place, once. The bookmark follows the move.
    /// If iOS refuses (the folder grant may not cover its parent), backups keep going to the old folder until the
    /// user picks a location again, which creates "Memori Backup".
    func migrateLegacyFolderName() {
        guard let name = folderName, Self.legacyFolderTitles.contains(name), let old = resolveFolder() else { return }
        let scoped = old.startAccessingSecurityScopedResource()
        defer { if scoped { old.stopAccessingSecurityScopedResource() } }
        let new = old.deletingLastPathComponent().appendingPathComponent(Self.folderTitle, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: new.path) else { return }
        var moved = false
        var coordError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: old, options: .forMoving, writingItemAt: new, options: .forReplacing,
                                       error: &coordError) { from, to in
            moved = (try? FileManager.default.moveItem(at: from, to: to)) != nil
        }
        guard moved else { return }
        let url = resolveFolder() ?? new
        if url.lastPathComponent == Self.folderTitle {
            if let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                defaults.set(data, forKey: Keys.folder)
            }
            defaults.set(Self.folderTitle, forKey: Keys.folderName)
            folderName = Self.folderTitle
        }
    }

    private func resolveFolder() -> URL? {
        guard let data = defaults.data(forKey: Keys.folder) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: Keys.folder)
        }
        return url
    }

    // MARK: - Backup

    func backupIfDue() async {
        migrateLegacyFolderName()
        guard autoEnabled, hasFolder, BackupSnapshot.isDue(last: lastBackup, now: .now) else { return }
        await backupNow()
    }

    func backupNow() async {
        migrateLegacyFolderName()
        guard !isWorking, let folder = resolveFolder() else { return }
        isWorking = true
        defer { isWorking = false }
        // Keep running briefly if the user just left the app.
        let task = UIApplication.shared.beginBackgroundTask(withName: "backup")
        defer { UIApplication.shared.endBackgroundTask(task) }

        await fillCloudIDs()
        let historyIDs = history?.ids ?? []
        let historyCloud = await Self.cloudIDs(for: historyIDs)
        var snapshot = makeSnapshot()
        snapshot.history = historyIDs.map { .init(localID: $0, cloudID: historyCloud[$0]) }
        do {
            let data = try BackupSnapshot.encode(snapshot)
            try await Self.write(data, into: folder)
            lastBackup = snapshot.createdAt
            defaults.set(snapshot.createdAt, forKey: Keys.last)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func fillCloudIDs() async {
        let missing = FetchDescriptor<ReviewRecord>(predicate: #Predicate { $0.cloudID == nil && $0.deletedAt == nil })
        let records = (try? context.fetch(missing)) ?? []
        guard !records.isEmpty else { return }
        let map = await Self.cloudIDs(for: records.map(\.assetID))
        for r in records { r.cloudID = map[r.assetID] }
        try? context.save()
    }

    private func makeSnapshot() -> BackupSnapshot {
        let records = (try? context.fetch(FetchDescriptor<ReviewRecord>())) ?? []
        let marks = (try? context.fetch(FetchDescriptor<Bookmark>())) ?? []
        let cloudByLocal = Dictionary(records.compactMap { r in r.cloudID.map { (r.assetID, $0) } }, uniquingKeysWith: { a, _ in a })
        let stats = try? context.fetch(FetchDescriptor<PlayerStats>()).first
        let game = stats.flatMap { try? JSONDecoder().decode(GameState.self, from: $0.stateData) } ?? GameState()
        let unlocked = ((try? context.fetch(FetchDescriptor<UnlockedAchievement>())) ?? [])
            .reduce(into: [String: Date]()) { $0[$1.id] = $1.date }
        return BackupSnapshot(
            createdAt: .now,
            game: game,
            unlocked: unlocked,
            reviews: records.map {
                .init(localID: $0.assetID, cloudID: $0.cloudID, decision: $0.decision, date: $0.date,
                      deletedAt: $0.deletedAt, bytes: $0.bytes, isScreenshot: $0.isScreenshot, isVideo: $0.isVideo)
            },
            bookmarks: marks.map { .init(localID: $0.assetID, cloudID: cloudByLocal[$0.assetID], date: $0.date) }
        )
    }

    @concurrent
    private nonisolated static func write(_ data: Data, into folder: URL) async throws {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let target = folder.appendingPathComponent(BackupSnapshot.fileName)
        var coordError: NSError?
        var writeError: Error?
        // Coordinated so iCloud Drive sees a single consistent update.
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordError) { url in
            do { try data.write(to: url, options: .atomic) } catch { writeError = error }
        }
        if let e = coordError ?? writeError { throw e }
    }

    @concurrent
    private nonisolated static func cloudIDs(for localIDs: [String]) async -> [String: String] {
        var out: [String: String] = [:]
        for chunk in stride(from: 0, to: localIDs.count, by: 500).map({ Array(localIDs[$0..<min($0 + 500, localIDs.count)]) }) {
            for (local, result) in PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: chunk) {
                if case .success(let cloud) = result { out[local] = cloud.stringValue }
            }
        }
        return out
    }

    @concurrent
    private nonisolated static func localIDs(forCloud cloudIDs: [String]) async -> [String: String] {
        var out: [String: String] = [:]
        let ids = cloudIDs.map { PHCloudIdentifier(stringValue: $0) }
        for chunk in stride(from: 0, to: ids.count, by: 500).map({ Array(ids[$0..<min($0 + 500, ids.count)]) }) {
            for (cloud, result) in PHPhotoLibrary.shared().localIdentifierMappings(for: chunk) {
                if case .success(let local) = result { out[cloud.stringValue] = local }
            }
        }
        return out
    }

    @concurrent
    private nonisolated static func existing(_ localIDs: [String]) async -> Set<String> {
        let r = PHAsset.fetchAssets(withLocalIdentifiers: localIDs, options: nil)
        return Set((0..<r.count).map { r.object(at: $0).localIdentifier })
    }

    // MARK: - Restore

    func read(_ url: URL) throws -> BackupSnapshot {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let coordError { throw coordError }
        return try BackupSnapshot.decode(result.get())
    }

    struct RestoreSummary {
        var restored: Int
        var skipped: Int
    }

    func restore(_ snapshot: BackupSnapshot, reviews: ReviewStore, game: GameStore, bookmarks: BookmarkStore) async -> RestoreSummary {
        isWorking = true
        defer { isWorking = false }

        let seen = snapshot.history ?? []
        let cloudIDs = Array(Set(snapshot.reviews.compactMap(\.cloudID) + snapshot.bookmarks.compactMap(\.cloudID) + seen.compactMap(\.cloudID)))
        let cloudToLocal = await Self.localIDs(forCloud: cloudIDs)
        let existingLocal = await Self.existing(snapshot.reviews.map(\.localID) + snapshot.bookmarks.map(\.localID) + seen.map(\.localID))
        history?.merge(restored: BackupSnapshot.remap(seen, cloudToLocal: cloudToLocal, existingLocal: existingLocal))
        let mapped = BackupSnapshot.remap(snapshot.reviews, cloudToLocal: cloudToLocal, existingLocal: existingLocal)
        let mappedMarks = BackupSnapshot.remap(snapshot.bookmarks, cloudToLocal: cloudToLocal, existingLocal: existingLocal)

        let current = (try? context.fetch(FetchDescriptor<ReviewRecord>())) ?? []
        var byID = Dictionary(current.map { ($0.assetID, $0) }, uniquingKeysWith: { a, _ in a })
        for r in mapped {
            let record = byID[r.localID] ?? {
                let new = ReviewRecord(assetID: r.localID, decision: r.decision, date: r.date, isScreenshot: r.isScreenshot, isVideo: r.isVideo)
                context.insert(new)
                byID[r.localID] = new
                return new
            }()
            record.decision = r.decision
            record.date = r.date
            record.deletedAt = r.deletedAt
            record.bytes = r.bytes
            record.cloudID = r.cloudID
        }
        let marked = Set(((try? context.fetch(FetchDescriptor<Bookmark>())) ?? []).map(\.assetID))
        for b in mappedMarks where !marked.contains(b.localID) {
            context.insert(Bookmark(assetID: b.localID, date: b.date))
        }
        game.replace(with: snapshot.game, unlocked: snapshot.unlocked)
        try? context.save()
        reviews.reload()
        bookmarks.reload()
        return RestoreSummary(restored: mapped.count, skipped: snapshot.reviews.count - mapped.count)
    }
}
