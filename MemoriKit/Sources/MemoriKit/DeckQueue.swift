import Foundation

public struct DeckEntry: Hashable, Sendable {
    public let index: Int
    public let id: String
}

/// Walks a fetch result (by index) lazily, skipping already-reviewed ids.
public struct DeckQueue: Sendable {
    private let order: [Int]?
    private let count: Int
    private var cursor = 0

    public init(count: Int) {
        self.count = count
        self.order = nil
    }

    public init(order: [Int]) {
        self.count = order.count
        self.order = order
    }

    public static func shuffled(count: Int, using rng: inout some RandomNumberGenerator) -> DeckQueue {
        DeckQueue(order: Array(0..<count).shuffled(using: &rng))
    }

    public static func shuffled(count: Int) -> DeckQueue {
        var rng = SystemRandomNumberGenerator()
        return shuffled(count: count, using: &rng)
    }

    public var isExhausted: Bool { cursor >= count }

    public mutating func next(_ n: Int, id: (Int) -> String, skip: (String) -> Bool) -> [DeckEntry] {
        var out: [DeckEntry] = []
        out.reserveCapacity(n)
        while out.count < n, cursor < count {
            let index = order?[cursor] ?? cursor
            cursor += 1
            let assetID = id(index)
            if !skip(assetID) { out.append(DeckEntry(index: index, id: assetID)) }
        }
        return out
    }
}
