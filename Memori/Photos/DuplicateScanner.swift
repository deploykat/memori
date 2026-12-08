import Foundation
import SwiftData
import MemoriKit

/// Near-duplicate and Similar groups, remembered across launches. The photos are compared by the single
/// background analysis pass (PeopleScanner), which reports progress here for the Duplicates tile.
@Observable
final class DuplicateScanner {
    private let context: ModelContext
    /// Unresolved Duplicates groups.
    private(set) var groups: [DuplicateGroupRecord] = []
    /// Unresolved Similar groups.
    private(set) var similarGroups: [DuplicateGroupRecord] = []
    var isScanning = false
    var progress: Double = 0
    /// Photos dated up to here were compared by the old date-cursor scan (nil = it never finished).
    let legacyScannedThrough: Date?

    init(context: ModelContext) {
        self.context = context
        let cursor = try? context.fetch(FetchDescriptor<DuplicateScanCursor>()).first
        legacyScannedThrough = (cursor?.knownImageCount ?? 0) > 0 ? cursor?.scannedThrough : nil
        let unresolved = FetchDescriptor<DuplicateGroupRecord>(
            predicate: #Predicate { !$0.resolved },
            sortBy: [SortDescriptor(\.firstDate, order: .reverse)]
        )
        let all = (try? context.fetch(unresolved)) ?? []
        groups = all.filter { !$0.isSimilar }
        similarGroups = all.filter(\.isSimilar)
    }

    func groups(similar: Bool) -> [DuplicateGroupRecord] { similar ? similarGroups : groups }

    /// Groups that still have ≥ 2 photos the user hasn't decided on.
    func pending(reviewed: Set<String>, similar: Bool = false) -> [DuplicateGroupRecord] {
        groups(similar: similar).filter { $0.assetIDs.count(where: { !reviewed.contains($0) }) >= 2 }
    }

    /// Redo: bring back every group of one kind (resolved ones included). Returns all member ids.
    func unresolveAll(similar: Bool = false) -> Set<String> {
        let all = ((try? context.fetch(FetchDescriptor<DuplicateGroupRecord>())) ?? []).filter { $0.isSimilar == similar }
        for g in all { g.resolved = false }
        set(all.sorted { $0.firstDate > $1.firstDate }, similar: similar)
        try? context.save()
        return Set(all.flatMap(\.assetIDs))
    }

    private func set(_ list: [DuplicateGroupRecord], similar: Bool) {
        if similar { similarGroups = list } else { groups = list }
    }

    func markResolved(_ group: DuplicateGroupRecord) {
        group.resolved = true
        set(groups(similar: group.isSimilar).filter { $0 !== group }, similar: group.isSimilar)
        try? context.save()
    }

    func unresolve(_ group: DuplicateGroupRecord) {
        group.resolved = false
        var list = groups(similar: group.isSimilar)
        if !list.contains(where: { $0 === group }) {
            list.append(group)
            list.sort { $0.firstDate > $1.firstDate }
            set(list, similar: group.isSimilar)
        }
    }

    /// Adds Similar groups found by the analysis pass. Groups already inside a Duplicates group are dropped;
    /// overlapping groups are folded together up to `SimilarGrouper.maxSize`.
    func mergeSimilar(_ found: [(ids: [String], firstDate: Date)]) {
        let dups = groups.map(\.assetIDs)
        for g in found where !SimilarGrouper.isCovered(g.ids, byDuplicates: dups) {
            switch SimilarGrouper.fold(g.ids, into: similarGroups.map { Set($0.assetIDs) }) {
            case .extend(let i, let ids):
                similarGroups[i].assetIDs = ids
            case .insert(let ids):
                let record = DuplicateGroupRecord(assetIDs: ids, firstDate: g.firstDate, isSimilar: true)
                context.insert(record)
                similarGroups.append(record)
            case .skip:
                break
            }
        }
        similarGroups.sort { $0.firstDate > $1.firstDate }
    }

    /// Adds groups found by the analysis pass; overlapping groups are folded together.
    func merge(_ found: [(ids: [String], firstDate: Date)]) {
        for g in found {
            let ids = Set(g.ids)
            if let existing = groups.first(where: { !ids.isDisjoint(with: $0.assetIDs) }) {
                existing.assetIDs = Array(Set(existing.assetIDs).union(ids)).sorted()
            } else {
                let record = DuplicateGroupRecord(assetIDs: g.ids, firstDate: g.firstDate)
                context.insert(record)
                groups.append(record)
            }
        }
        groups.sort { $0.firstDate > $1.firstDate }
    }
}
