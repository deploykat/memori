import Foundation

public struct Achievement: Identifiable, Sendable {
    public enum Metric: Sendable {
        case totalSwipes, bytesFreed, yearsVisited, monthsCleared, yearsCleared
        case screenshotsDeleted, maxVideoBytesInDay, onThisDayDays, duplicateGroupsResolved
        case likes, collected
    }

    public let id: String
    public let title: String
    public let detail: String
    /// SF Symbol name.
    public let symbol: String
    public let metric: Metric
    public let target: Int64

    public func value(_ s: GameState) -> Int64 {
        switch metric {
        case .totalSwipes: Int64(s.totalSwipes)
        case .bytesFreed: s.bytesFreed
        case .yearsVisited: Int64(s.visitedYears.count)
        case .monthsCleared: Int64(s.clearedMonths.count)
        case .yearsCleared: Int64(s.clearedYears.count)
        case .screenshotsDeleted: Int64(s.screenshotsDeleted)
        case .maxVideoBytesInDay: s.maxVideoBytesInDay
        case .onThisDayDays: Int64(s.onThisDayDays)
        case .duplicateGroupsResolved: Int64(s.duplicateGroupsResolved)
        case .likes: Int64(s.totalLikes)
        case .collected: Int64(s.totalCollected)
        }
    }

    public func isMet(_ s: GameState) -> Bool { value(s) >= target }

    public func progress(_ s: GameState) -> Double {
        min(1, Double(value(s)) / Double(target))
    }
}

public enum Achievements {
    private static let MB: Int64 = 1_000_000
    private static let GB: Int64 = 1_000_000_000

    public static let all: [Achievement] = [
        .init(id: "swipes.100", title: "First Steps", detail: "Revisit 100 memories", symbol: "leaf", metric: .totalSwipes, target: 100),
        .init(id: "swipes.1000", title: "Down the Lane", detail: "Revisit 1,000 memories", symbol: "camera.macro", metric: .totalSwipes, target: 1_000),
        .init(id: "swipes.10000", title: "Keeper of Days", detail: "Revisit 10,000 memories", symbol: "photo.on.rectangle.angled", metric: .totalSwipes, target: 10_000),
        .init(id: "swipes.50000", title: "A Lifetime", detail: "Revisit 50,000 memories", symbol: "book.closed", metric: .totalSwipes, target: 50_000),

        .init(id: "bytes.100m", title: "A Little Lighter", detail: "Free 100 MB", symbol: "externaldrive", metric: .bytesFreed, target: 100 * MB),
        .init(id: "bytes.1g", title: "Room to Breathe", detail: "Free 1 GB", symbol: "externaldrive.badge.checkmark", metric: .bytesFreed, target: GB),
        .init(id: "bytes.10g", title: "Spring Cleaning", detail: "Free 10 GB", symbol: "sparkles", metric: .bytesFreed, target: 10 * GB),
        .init(id: "bytes.100g", title: "Travelling Light", detail: "Free 100 GB", symbol: "suitcase", metric: .bytesFreed, target: 100 * GB),
        .init(id: "bytes.250g", title: "Light as a Petal", detail: "Free 250 GB", symbol: "wind", metric: .bytesFreed, target: 250 * GB),
        .init(id: "bytes.500g", title: "Half a Terabyte", detail: "Free 500 GB", symbol: "server.rack", metric: .bytesFreed, target: 500 * GB),
        .init(id: "bytes.1t", title: "Weightless", detail: "Free 1 TB", symbol: "cloud", metric: .bytesFreed, target: 1_000 * GB),

        .init(id: "years.visited.5", title: "Five Autumns", detail: "Visit memories from 5 different years", symbol: "calendar", metric: .yearsVisited, target: 5),
        .init(id: "years.visited.10", title: "A Decade Back", detail: "Visit memories from 10 different years", symbol: "calendar.badge.clock", metric: .yearsVisited, target: 10),

        .init(id: "months.1", title: "A Month Remembered", detail: "Look back through a whole month", symbol: "checkmark.seal", metric: .monthsCleared, target: 1),
        .init(id: "months.12", title: "Twelve Months", detail: "Look back through 12 months", symbol: "checkmark.seal.fill", metric: .monthsCleared, target: 12),
        .init(id: "years.1", title: "Year in Review", detail: "Look back through a whole year", symbol: "trophy", metric: .yearsCleared, target: 1),

        .init(id: "screenshots.500", title: "Screenshot Sweep", detail: "Let go of 500 screenshots", symbol: "camera.viewfinder", metric: .screenshotsDeleted, target: 500),
        .init(id: "video.1g.day", title: "Making Room", detail: "Let go of over 1 GB of video in one day", symbol: "film.stack", metric: .maxVideoBytesInDay, target: GB),
        .init(id: "onthisday.7", title: "Nostalgia", detail: "Use On This Day on 7 days", symbol: "clock.arrow.circlepath", metric: .onThisDayDays, target: 7),
        .init(id: "duplicates.50", title: "Twin Finder", detail: "Resolve 50 duplicate groups", symbol: "square.on.square", metric: .duplicateGroupsResolved, target: 50),
        .init(id: "like.first", title: "First Like", detail: "Like a photo", symbol: "heart.fill", metric: .likes, target: 1),
    ]

    /// Achievements from earlier versions (combo, streak, level) that no longer exist.
    public static let removedIDs: Set<String> = [
        "combo.10", "combo.25", "combo.50", "combo.100",
        "streak.3", "streak.7", "streak.30", "level.10",
    ]

    /// Drops unlocked entries for removed achievements.
    public static func filterUnlocked(_ unlocked: [String: Date]) -> [String: Date] {
        unlocked.filter { !removedIDs.contains($0.key) }
    }

    public static func newlyUnlocked(_ s: GameState, alreadyUnlocked: Set<String>) -> [Achievement] {
        all.filter { !alreadyUnlocked.contains($0.id) && $0.isMet(s) }
    }
}
