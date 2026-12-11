import Foundation

/// Everything worth keeping across reinstalls / devices. Duplicate groups are not included: they're rescanned.
public struct BackupSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let fileName = "Memori-backup.json"
    /// Names written by earlier versions (when the app was called Nuke); restore still accepts them.
    public static let legacyFileNames = ["Nuke-backup.json"]
    public static let autoInterval: TimeInterval = 600

    public struct Review: Codable, Equatable, Sendable {
        public var localID: String
        /// iCloud Photos identifier: stable across devices, unlike `localID`.
        public var cloudID: String?
        public var decision: Decision
        public var date: Date
        public var deletedAt: Date?
        public var bytes: Int64
        public var isScreenshot: Bool
        public var isVideo: Bool

        public init(localID: String, cloudID: String?, decision: Decision, date: Date, deletedAt: Date?, bytes: Int64, isScreenshot: Bool, isVideo: Bool) {
            self.localID = localID
            self.cloudID = cloudID
            self.decision = decision
            self.date = date
            self.deletedAt = deletedAt
            self.bytes = bytes
            self.isScreenshot = isScreenshot
            self.isVideo = isVideo
        }
    }

    public struct Bookmark: Codable, Equatable, Sendable {
        public var localID: String
        public var cloudID: String?
        public var date: Date

        public init(localID: String, cloudID: String?, date: Date) {
            self.localID = localID
            self.cloudID = cloudID
            self.date = date
        }
    }

    public var version = BackupSnapshot.currentVersion
    public var createdAt: Date
    public var game: GameState
    public var unlocked: [String: Date]
    public var reviews: [Review]
    public var bookmarks: [Bookmark]
    /// History tab (photos seen in decks), newest first. nil in backups made before History existed.
    public var history: [HistoryEntry]?

    public struct HistoryEntry: Codable, Equatable, Sendable {
        public var localID: String
        public var cloudID: String?

        public init(localID: String, cloudID: String?) {
            self.localID = localID
            self.cloudID = cloudID
        }
    }

    public init(createdAt: Date, game: GameState, unlocked: [String: Date], reviews: [Review], bookmarks: [Bookmark],
                history: [HistoryEntry]? = nil) {
        self.createdAt = createdAt
        self.game = game
        self.unlocked = unlocked
        self.reviews = reviews
        self.bookmarks = bookmarks
        self.history = history
    }

    public static func encode(_ s: BackupSnapshot) throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return try e.encode(s)
    }

    public static func decode(_ data: Data) throws -> BackupSnapshot {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(BackupSnapshot.self, from: data)
    }

    public static func isDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) > autoInterval
    }

    /// Points backed-up reviews at this device's assets: cloud id match first, then same local id.
    /// Already-deleted entries are kept as history; undecided-on-this-device pending deletes are dropped.
    public static func remap(_ reviews: [Review], cloudToLocal: [String: String], existingLocal: Set<String>) -> [Review] {
        reviews.compactMap { r in
            var r = r
            if let c = r.cloudID, let local = cloudToLocal[c] {
                r.localID = local
                return r
            }
            if existingLocal.contains(r.localID) || r.deletedAt != nil { return r }
            return nil
        }
    }

    /// History ids on this device, in the backed-up order: cloud id match first, then the same local id.
    public static func remap(_ history: [HistoryEntry], cloudToLocal: [String: String], existingLocal: Set<String>) -> [String] {
        history.compactMap { h in
            if let c = h.cloudID, let local = cloudToLocal[c] { return local }
            return existingLocal.contains(h.localID) ? h.localID : nil
        }
    }

    public static func remap(_ bookmarks: [Bookmark], cloudToLocal: [String: String], existingLocal: Set<String>) -> [Bookmark] {
        bookmarks.compactMap { b in
            var b = b
            if let c = b.cloudID, let local = cloudToLocal[c] {
                b.localID = local
                return b
            }
            return existingLocal.contains(b.localID) ? b : nil
        }
    }
}
