import Foundation
import SwiftData
import MemoriKit

@Model
final class ReviewRecord {
    @Attribute(.unique) var assetID: String
    var decisionRaw: String
    var date: Date
    /// Set once the asset was actually removed from the photo library.
    var deletedAt: Date?
    var bytes: Int64
    var isScreenshot: Bool
    var isVideo: Bool
    /// iCloud Photos identifier, filled in lazily at backup time so restores can find the photo on another device.
    var cloudID: String? = nil
    /// Set when this swipe replaced an earlier decision (a re-swipe); `ReviewStore.undo` restores it.
    @Transient var previous: (decision: Decision, date: Date)? = nil

    init(assetID: String, decision: Decision, date: Date, isScreenshot: Bool, isVideo: Bool) {
        self.assetID = assetID
        self.decisionRaw = decision.rawValue
        self.date = date
        self.bytes = 0
        self.isScreenshot = isScreenshot
        self.isVideo = isVideo
    }

    var decision: Decision {
        get { Decision(rawValue: decisionRaw) ?? .keep }
        set { decisionRaw = newValue.rawValue }
    }
}

/// Singleton row holding the encoded `GameState`.
@Model
final class PlayerStats {
    var stateData: Data

    init(stateData: Data) {
        self.stateData = stateData
    }
}

@Model
final class UnlockedAchievement {
    @Attribute(.unique) var id: String
    var date: Date

    init(id: String, date: Date) {
        self.id = id
        self.date = date
    }
}

/// "Look at this later" list.
@Model
final class Bookmark {
    @Attribute(.unique) var assetID: String
    var date: Date

    init(assetID: String, date: Date) {
        self.assetID = assetID
        self.date = date
    }
}

@Model
final class DuplicateGroupRecord {
    var assetIDs: [String]
    var firstDate: Date
    var resolved: Bool
    /// True for Similar groups. False rows are from the removed Duplicates category and are ignored.
    var isSimilar: Bool = false

    init(assetIDs: [String], firstDate: Date, isSimilar: Bool = false) {
        self.assetIDs = assetIDs
        self.firstDate = firstDate
        self.resolved = false
        self.isSimilar = isSimilar
    }
}

/// Singleton left from the old date-cursor duplicate scan. Unused; kept so existing stores open without a migration.
@Model
final class DuplicateScanCursor {
    var scannedThrough: Date
    /// Image count after the last complete pass; used to notice photos imported with older dates.
    var knownImageCount: Int = 0

    init(scannedThrough: Date) {
        self.scannedThrough = scannedThrough
    }
}

/// Result of the background photo analysis (people, quality, document, camera origin) for one photo.
@Model
final class PeopleScanResult {
    @Attribute(.unique) var assetID: String
    var hasPeople: Bool
    var date: Date
    /// Vision aesthetics score (-1…1); nil for rows from before the quality scan existed.
    var quality: Double? = nil
    /// Vision says it's a receipt / document / screen photo.
    var isUtility: Bool? = nil
    /// Has camera make/model in EXIF; false suggests it was saved from another app.
    var fromCamera: Bool? = nil
    /// Number of confident face detections (Lab: with / without people / group shots).
    var faceCount: Int? = nil
    /// Comma-separated Vision classifier labels (Lab content filters); nil = not classified yet.
    var labels: String? = nil
    /// Compared for the removed Duplicates category. Unused; kept so existing stores open without a migration.
    var dupChecked: Bool = false
    /// Compared against its time-neighbours for Similar groups (added later, so old rows get a second pass).
    var similarChecked: Bool = false
    /// Rows written for screenshots by the old Duplicates scan; they're in no analysis category.
    var isScreenshot: Bool = false

    init(assetID: String, hasPeople: Bool, date: Date) {
        self.assetID = assetID
        self.hasPeople = hasPeople
        self.date = date
    }
}
