import Foundation

public enum Decision: String, Codable, Sendable {
    case keep, delete
}

public enum DeckMode: String, Codable, Sendable, CaseIterable {
    case month, random, screenshots, videos, onThisDay, recents, duplicates, noPeople
    case lowQuality, documents, savedFromApps, bursts, similar
}

public struct MonthKey: Hashable, Codable, Sendable, Comparable {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public static func < (a: MonthKey, b: MonthKey) -> Bool {
        (a.year, a.month) < (b.year, b.month)
    }
}

/// All persistent game progress. Stored as one JSON blob by the app.
public struct GameState: Codable, Equatable, Sendable {
    public var totalSwipes = 0
    public var totalKept = 0
    /// Swiped left but not yet confirmed in the trash.
    public var totalMarkedForDelete = 0
    public var totalDeleted = 0
    public var bytesFreed: Int64 = 0
    public var screenshotsDeleted = 0

    public var videoBytesToday: Int64 = 0
    public var videoBytesDay: Date?
    public var maxVideoBytesInDay: Int64 = 0

    public var onThisDayDays = 0
    public var lastOnThisDayDay: Date?

    public var clearedMonths: Set<MonthKey> = []
    public var clearedYears: Set<Int> = []

    public var duplicateGroupsResolved = 0
    public var totalLikes = 0
    public var totalCollected = 0
    /// Distinct photo years the user has swiped through.
    public var visitedYears: Set<Int> = []
    /// Completed shares of a photo or video (one share sheet = one, however many items).
    public var totalShared = 0

    public init() {}
}

extension GameState {
    /// Tolerates missing keys so saves from older app versions keep decoding as fields are added.
    /// Removed keys (xp, combo, streak, ...) in old saves and backups are ignored.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T {
            try c.decodeIfPresent(T.self, forKey: key) ?? fallback
        }
        self.init()
        totalSwipes = try v(.totalSwipes, totalSwipes)
        totalKept = try v(.totalKept, totalKept)
        totalMarkedForDelete = try v(.totalMarkedForDelete, totalMarkedForDelete)
        totalDeleted = try v(.totalDeleted, totalDeleted)
        bytesFreed = try v(.bytesFreed, bytesFreed)
        screenshotsDeleted = try v(.screenshotsDeleted, screenshotsDeleted)
        videoBytesToday = try v(.videoBytesToday, videoBytesToday)
        videoBytesDay = try c.decodeIfPresent(Date.self, forKey: .videoBytesDay)
        maxVideoBytesInDay = try v(.maxVideoBytesInDay, maxVideoBytesInDay)
        onThisDayDays = try v(.onThisDayDays, onThisDayDays)
        lastOnThisDayDay = try c.decodeIfPresent(Date.self, forKey: .lastOnThisDayDay)
        clearedMonths = try v(.clearedMonths, clearedMonths)
        clearedYears = try v(.clearedYears, clearedYears)
        duplicateGroupsResolved = try v(.duplicateGroupsResolved, duplicateGroupsResolved)
        totalLikes = try v(.totalLikes, totalLikes)
        totalCollected = try v(.totalCollected, totalCollected)
        visitedYears = try v(.visitedYears, visitedYears)
        totalShared = try v(.totalShared, totalShared)
    }
}

public enum GameEngine {
    public static func swipe(_ s: inout GameState, _ decision: Decision, mode: DeckMode, photoYear: Int?, at now: Date, calendar: Calendar = .current) {
        s.totalSwipes += 1
        switch decision {
        case .keep: s.totalKept += 1
        case .delete: s.totalMarkedForDelete += 1
        }
        if let photoYear { s.visitedYears.insert(photoYear) }

        if mode == .onThisDay {
            let day = calendar.startOfDay(for: now)
            if s.lastOnThisDayDay != day {
                s.lastOnThisDayDay = day
                s.onThisDayDays += 1
            }
        }
    }

    /// Undo takes the swipe back; years already visited stay visited.
    public static func undo(_ s: inout GameState, _ decision: Decision) {
        s.totalSwipes = max(0, s.totalSwipes - 1)
        switch decision {
        case .keep: s.totalKept = max(0, s.totalKept - 1)
        case .delete: s.totalMarkedForDelete = max(0, s.totalMarkedForDelete - 1)
        }
    }

    /// Changing a decision during the end-of-deck review.
    public static func flip(_ s: inout GameState, from old: Decision) {
        switch old {
        case .delete:
            s.totalMarkedForDelete = max(0, s.totalMarkedForDelete - 1)
            s.totalKept += 1
        case .keep:
            s.totalKept = max(0, s.totalKept - 1)
            s.totalMarkedForDelete += 1
        }
    }

    /// Restoring an item from the trash (it becomes a keep).
    public static func restoreFromTrash(_ s: inout GameState) {
        s.totalMarkedForDelete = max(0, s.totalMarkedForDelete - 1)
        s.totalKept += 1
    }

    public static func confirmDeletion(_ s: inout GameState, count: Int, bytes: Int64, screenshots: Int, videoBytes: Int64, at now: Date, calendar: Calendar = .current) {
        s.totalDeleted += count
        s.totalMarkedForDelete = max(0, s.totalMarkedForDelete - count)
        s.bytesFreed += bytes
        s.screenshotsDeleted += screenshots

        let day = calendar.startOfDay(for: now)
        if s.videoBytesDay != day {
            s.videoBytesDay = day
            s.videoBytesToday = 0
        }
        s.videoBytesToday += videoBytes
        s.maxVideoBytesInDay = max(s.maxVideoBytesInDay, s.videoBytesToday)
    }

    public static func recordLike(_ s: inout GameState) {
        s.totalLikes += 1
    }

    /// A share sheet finished with the photo or video actually sent.
    public static func recordShared(_ s: inout GameState) {
        s.totalShared += 1
    }

    public static func recordCollected(_ s: inout GameState) {
        s.totalCollected += 1
    }

    public static func resolveDuplicateGroup(_ s: inout GameState) {
        s.duplicateGroupsResolved += 1
    }

    /// Returns true the first time a month is cleared.
    @discardableResult
    public static func markMonthCleared(_ s: inout GameState, _ month: MonthKey) -> Bool {
        s.clearedMonths.insert(month).inserted
    }

    @discardableResult
    public static func markYearCleared(_ s: inout GameState, _ year: Int) -> Bool {
        s.clearedYears.insert(year).inserted
    }
}
