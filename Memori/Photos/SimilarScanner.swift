import Foundation
import SwiftData
import MemoriKit

/// Similar groups, remembered across launches. The photos are compared by the single background analysis
/// pass (PeopleScanner), which reports progress here for the Similar tile.
/// Rows are `DuplicateGroupRecord`s with `isSimilar`; rows from the removed Duplicates category are ignored.
@Observable
final class SimilarScanner {
    private let context: ModelContext
    /// Unresolved Similar groups, newest first.
    private(set) var groups: [DuplicateGroupRecord] = []
    var isScanning = false
    var progress: Double = 0

    init(context: ModelContext) {
        self.context = context
        let unresolved = FetchDescriptor<DuplicateGroupRecord>(
            predicate: #Predicate { !$0.resolved && $0.isSimilar },
            sortBy: [SortDescriptor(\.firstDate, order: .reverse)]
        )
        groups = (try? context.fetch(unresolved)) ?? []
    }

    /// Groups that still have ≥ 2 photos the user hasn't decided on.
    func pending(reviewed: Set<String>) -> [DuplicateGroupRecord] {
        groups.filter { $0.assetIDs.count(where: { !reviewed.contains($0) }) >= 2 }
    }

    /// Redo: bring back every group (resolved ones included). Returns all member ids.
    func unresolveAll() -> Set<String> {
        let all = ((try? context.fetch(FetchDescriptor<DuplicateGroupRecord>(predicate: #Predicate { $0.isSimilar }))) ?? [])
        for g in all { g.resolved = false }
        groups = all.sorted { $0.firstDate > $1.firstDate }
        try? context.save()
        return Set(all.flatMap(\.assetIDs))
    }

    func markResolved(_ group: DuplicateGroupRecord) {
        group.resolved = true
        groups.removeAll { $0 === group }
        try? context.save()
    }

    func unresolve(_ group: DuplicateGroupRecord) {
        group.resolved = false
        if !groups.contains(where: { $0 === group }) {
            groups.append(group)
            groups.sort { $0.firstDate > $1.firstDate }
        }
    }

    /// Adds groups found by the analysis pass; overlapping groups are folded together up to `SimilarGrouper.maxSize`.
    func merge(_ found: [(ids: [String], firstDate: Date)]) {
        for g in found {
            switch SimilarGrouper.fold(g.ids, into: groups.map { Set($0.assetIDs) }) {
            case .extend(let i, let ids):
                groups[i].assetIDs = ids
            case .insert(let ids):
                let record = DuplicateGroupRecord(assetIDs: ids, firstDate: g.firstDate, isSimilar: true)
                context.insert(record)
                groups.append(record)
            case .skip:
                break
            }
        }
        groups.sort { $0.firstDate > $1.firstDate }
    }
}
