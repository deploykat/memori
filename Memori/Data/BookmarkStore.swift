import Foundation
import SwiftData

/// The "Collection": photos the user saved to look at later (stored as `Bookmark` rows).
@Observable
final class BookmarkStore {
    private let context: ModelContext
    private(set) var ids: [String] = []

    init(context: ModelContext) {
        self.context = context
        reload()
    }

    func reload() {
        let all = FetchDescriptor<Bookmark>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        ids = ((try? context.fetch(all)) ?? []).map(\.assetID)
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Returns true when the photo was added.
    @discardableResult
    func toggle(_ id: String) -> Bool {
        if let existing = try? context.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { $0.assetID == id })).first {
            context.delete(existing)
            ids.removeAll { $0 == id }
            return false
        } else {
            context.insert(Bookmark(assetID: id, date: .now))
            ids.insert(id, at: 0)
            return true
        }
    }
}
