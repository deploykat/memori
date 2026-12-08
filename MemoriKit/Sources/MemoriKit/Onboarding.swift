import Foundation

public enum FirstMemoryChoice: Equatable, Sendable { case onThisDay, month(MonthKey), random }

public enum FirstMemory {
    /// onThisDayCount > 0 and months with count > 0 are candidates; random only if nothing else.
    public static func pick<R: RandomNumberGenerator>(onThisDayCount: Int, months: [(MonthKey, Int)], using rng: inout R) -> FirstMemoryChoice {
        var candidates: [FirstMemoryChoice] = []
        if onThisDayCount > 0 { candidates.append(.onThisDay) }
        for (key, count) in months where count > 0 { candidates.append(.month(key)) }
        return candidates.randomElement(using: &rng) ?? .random
    }
}

/// `focus` (supporters): tap the photo to hide everything else. Shown when a supporter opens a deck, so it appears on
/// the first deck after buying too.
public enum Tip: String, CaseIterable, Sendable { case swipeDownAlbum, share, trashSafe, homeCategories, focus }

public enum TipEvent: Sendable { case swiped(total: Int), deleted, deckEnded, deckOpened(supporter: Bool) }

public enum Tips {
    /// The tip to show for this event, or nil. Never returns a tip in `seen`.
    public static func next(after event: TipEvent, seen: Set<Tip>) -> Tip? {
        let tip: Tip?
        switch event {
        case .swiped(let total):
            switch total {
            case 1: tip = .swipeDownAlbum
            case 3: tip = .share
            default: tip = nil
            }
        case .deleted: tip = .trashSafe
        case .deckEnded: tip = .homeCategories
        case .deckOpened(let supporter): tip = supporter ? .focus : nil
        }
        guard let tip, !seen.contains(tip) else { return nil }
        return tip
    }
}
