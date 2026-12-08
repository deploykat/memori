import Foundation

public enum PeopleClassifier {
    public struct Detection: Sendable {
        public let confidence: Float
        /// Fraction of the image covered by the detection's bounding box (0…1).
        public let area: Double

        public init(confidence: Float, area: Double) {
            self.confidence = confidence
            self.area = area
        }
    }

    public static let minFaceConfidence: Float = 0.6
    public static let minHumanConfidence: Float = 0.7
    /// Smaller boxes are almost always false positives on a 512 px thumbnail.
    public static let minArea = 0.001

    public static func hasPeople(faces: [Detection], humans: [Detection]) -> Bool {
        faces.contains { $0.confidence >= minFaceConfidence && $0.area >= minArea }
            || humans.contains { $0.confidence >= minHumanConfidence && $0.area >= minArea }
    }
}

/// Running tally for the "No People" background scan.
public struct PeopleScanProgress: Sendable, Equatable {
    public var total: Int
    public private(set) var scanned = 0
    public private(set) var withoutPeople = 0

    public init(total: Int, scanned: Int = 0) {
        self.total = total
        self.scanned = scanned
    }

    public mutating func record(_ ids: [String], withoutPeople clear: [String]) {
        scanned += ids.count
        withoutPeople += clear.count
    }

    public var fraction: Double { total == 0 ? 1 : min(1, Double(scanned) / Double(total)) }
    public var isComplete: Bool { scanned >= total }
}

/// What the background analysis learned about a photo, and the categories that follow from it.
public struct PhotoTraits: Sendable, Equatable {
    public var quality: Double?
    public var isUtility: Bool?
    public var fromCamera: Bool?

    /// Calibrated on blurred (-0.38) / darkened (-0.43) vs normal (+0.7…0.9) photos.
    public static let lowQualityThreshold = -0.3

    public init(quality: Double?, isUtility: Bool?, fromCamera: Bool?) {
        self.quality = quality
        self.isUtility = isUtility
        self.fromCamera = fromCamera
    }

    public var isLowQuality: Bool { (quality ?? 1) < Self.lowQualityThreshold && isUtility != true }
    public var isDocument: Bool { isUtility == true }
    public var isSavedFromApp: Bool { fromCamera == false }
}
