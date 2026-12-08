import Foundation
import Photos
import SwiftData
import MemoriKit

/// Remembers every swipe decision. `reviewed` is the in-memory index used to skip cleared assets.
@Observable
final class ReviewStore {
    private let context: ModelContext
    private(set) var reviewed: Set<String> = []
    /// Swiped left, waiting in the in-app trash (newest first).
    private(set) var trash: [ReviewRecord] = []

    init(context: ModelContext) {
        self.context = context
        load()
    }

    func reload() { load() }

    private func load() {
        var all = FetchDescriptor<ReviewRecord>()
        all.propertiesToFetch = [\.assetID]
        reviewed = Perf.measure("load.reviewed") { Set(((try? context.fetch(all)) ?? []).map(\.assetID)) }

        let deleteRaw = Decision.delete.rawValue
        let pending = FetchDescriptor<ReviewRecord>(
            predicate: #Predicate { $0.decisionRaw == deleteRaw && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        trash = (try? context.fetch(pending)) ?? []
    }

    var trashBytes: Int64 { trash.reduce(0) { $0 + $1.bytes } }

    /// Photos a deck of `source` leaves out: the reviewed ones, except in an Expert deck that includes them.
    func skippedIDs(for source: DeckSource) -> Set<String> {
        if case .lab(let q) = source, q.includeReviewed { return [] }
        return reviewed
    }

    @discardableResult
    func record(_ asset: PHAsset, decision: Decision, at now: Date = .now) -> ReviewRecord {
        let record: ReviewRecord
        if let old = try? self.record(for: asset.localIdentifier) {
            // Re-swiping an already reviewed photo (Expert, "Include already swiped") updates its record.
            trash.removeAll { $0.assetID == old.assetID }
            old.previous = (old.decision, old.date)
            old.decision = decision
            old.date = now
            record = old
        } else {
            record = ReviewRecord(
                assetID: asset.localIdentifier,
                decision: decision,
                date: now,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isVideo: asset.mediaType == .video
            )
            context.insert(record)
        }
        reviewed.insert(record.assetID)
        if decision == .delete {
            trash.insert(record, at: 0)
            Task { await self.fillSize(of: record) }
        }
        return record
    }

    func undo(_ record: ReviewRecord) {
        if let before = record.previous {
            // A re-swipe: go back to the earlier decision (and its place in Trash) instead of forgetting it.
            record.previous = nil
            record.decision = before.decision
            record.date = before.date
            trash.removeAll { $0.assetID == record.assetID }
            if before.decision == .delete, record.deletedAt == nil {
                trash.append(record)
                trash.sort { $0.date > $1.date }
            }
            return
        }
        reviewed.remove(record.assetID)
        trash.removeAll { $0.assetID == record.assetID }
        context.delete(record)
    }

    /// Switches keep ↔ delete during the end-of-deck review.
    func flip(_ record: ReviewRecord) {
        switch record.decision {
        case .delete:
            record.decision = .keep
            trash.removeAll { $0.assetID == record.assetID }
        case .keep:
            record.decision = .delete
            trash.insert(record, at: 0)
            if record.bytes == 0 { Task { await self.fillSize(of: record) } }
        }
    }

    func record(for assetID: String) throws -> ReviewRecord? {
        try context.fetch(FetchDescriptor<ReviewRecord>(predicate: #Predicate { $0.assetID == assetID })).first
    }

    /// Redo: forget "keep" decisions among `ids` so those photos can be swiped again.
    /// Deleted photos and photos waiting in Trash are untouched. Returns how many were reset.
    @discardableResult
    func resetKeeps(_ ids: Set<String>) -> Int {
        let keepRaw = Decision.keep.rawValue
        let kept = (try? context.fetch(FetchDescriptor<ReviewRecord>(predicate: #Predicate { $0.decisionRaw == keepRaw && $0.deletedAt == nil }))) ?? []
        let reset = kept.filter { ids.contains($0.assetID) }
        for r in reset {
            reviewed.remove(r.assetID)
            context.delete(r)
        }
        try? context.save()
        return reset.count
    }

    /// Undo of a restore: back into the trash as a delete.
    func returnToTrash(_ record: ReviewRecord) {
        record.decision = .delete
        if !trash.contains(where: { $0.assetID == record.assetID }) { trash.insert(record, at: 0) }
    }

    /// Moves an item out of the trash; it counts as kept.
    func restore(_ record: ReviewRecord) {
        record.decision = .keep
        trash.removeAll { $0.assetID == record.assetID }
    }

    /// (when, bytes) of every photo actually deleted, for the Progress chart.
    /// Same as `deletions()`, read on a background context (thousands of rows on a well-used library).
    func deletionsInBackground() async -> [(Date, Int64)] {
        await Self.readDeletions(context.container)
    }

    @concurrent
    private nonisolated static func readDeletions(_ container: ModelContainer) async -> [(Date, Int64)] {
        let context = ModelContext(container)
        let deleted = FetchDescriptor<ReviewRecord>(predicate: #Predicate { $0.deletedAt != nil })
        return ((try? context.fetch(deleted)) ?? []).compactMap { r in r.deletedAt.map { ($0, r.bytes) } }
    }

    func deletions() -> [(Date, Int64)] {
        let deleted = FetchDescriptor<ReviewRecord>(predicate: #Predicate { $0.deletedAt != nil })
        return ((try? context.fetch(deleted)) ?? []).compactMap { r in r.deletedAt.map { ($0, r.bytes) } }
    }

    func markDeleted(_ records: [ReviewRecord], at now: Date = .now) {
        let ids = Set(records.map(\.assetID))
        for r in records { r.deletedAt = now }
        trash.removeAll { ids.contains($0.assetID) }
        try? context.save()
    }

    /// Drops trash items whose asset disappeared from the library (deleted elsewhere).
    func pruneTrash(existing: Set<String>) {
        let gone = trash.filter { !existing.contains($0.assetID) }
        guard !gone.isEmpty else { return }
        markDeleted(gone)
    }

    func save() {
        try? context.save()
    }

    private func fillSize(of record: ReviewRecord) async {
        let id = record.assetID
        let sizes = await AssetSize.bytes(for: [id])
        record.bytes = sizes[id] ?? 0
    }

    /// Re-measures trash items that still have no size (e.g. app quit before measuring).
    func measureMissingSizes() async {
        let missing = trash.filter { $0.bytes == 0 }
        guard !missing.isEmpty else { return }
        let sizes = await AssetSize.bytes(for: missing.map(\.assetID))
        for r in missing { r.bytes = sizes[r.assetID] ?? 0 }
    }
}
