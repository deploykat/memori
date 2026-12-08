import Foundation

/// Content groups built from Vision's image classifier labels.
public enum ContentTag: String, Codable, CaseIterable, Sendable, Hashable, Comparable {
    case pets, food, nature, documents, vehicles, kids

    public var title: String {
        switch self {
        case .pets: "Pets & Animals"
        case .food: "Food & Drinks"
        case .nature: "Nature"
        case .documents: "Documents"
        case .vehicles: "Vehicles"
        case .kids: "Kids"
        }
    }

    public var symbol: String {
        switch self {
        case .pets: "pawprint.fill"
        case .food: "fork.knife"
        case .nature: "leaf.fill"
        case .documents: "doc.text.fill"
        case .vehicles: "car.fill"
        case .kids: "figure.and.child.holdinghands"
        }
    }

    /// Classifier identifiers that count for each tag.
    static let labels: [ContentTag: Set<String>] = [
        .pets: ["animal", "dog", "cat", "bird"],
        .food: ["food", "dessert", "drink", "fruit", "seafood"],
        .nature: ["sky", "mountain", "beach", "plant", "flower", "tree", "water", "snow"],
        .documents: ["document", "receipt"],
        .vehicles: ["vehicle", "car"],
        .kids: ["baby"],
    ]

    public static func tags(fromLabels labels: some Sequence<String>) -> Set<ContentTag> {
        let set = Set(labels)
        return Set(allCases.filter { !Self.labels[$0, default: []].isDisjoint(with: set) })
    }

    public static func < (a: ContentTag, b: ContentTag) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// Special photo/video kinds PhotoKit reports (media subtypes, bursts, edits).
public enum MediaKind: String, Codable, CaseIterable, Sendable, Hashable, Comparable {
    case live, portrait, panorama, hdr, burst, edited, sloMo, timeLapse, cinematic

    public var title: String {
        switch self {
        case .live: "Live Photos"
        case .portrait: "Portrait"
        case .panorama: "Panoramas"
        case .hdr: "HDR"
        case .burst: "Bursts"
        case .edited: "Edited"
        case .sloMo: "Slo-mo"
        case .timeLapse: "Time-lapse"
        case .cinematic: "Cinematic"
        }
    }

    public var symbol: String {
        switch self {
        case .live: "livephoto"
        case .portrait: "f.cursive.circle"
        case .panorama: "pano"
        case .hdr: "camera.aperture"
        case .burst: "square.stack.3d.down.right"
        case .edited: "slider.horizontal.3"
        case .sloMo: "slowmo"
        case .timeLapse: "timelapse"
        case .cinematic: "film"
        }
    }

    public var isVideoKind: Bool { [.sloMo, .timeLapse, .cinematic].contains(self) }

    public static func < (a: MediaKind, b: MediaKind) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// What Expert knows about one photo or video. nil fields = not analysed yet.
public struct LabItem: Sendable {
    public let id: String
    public let date: Date
    public let isVideo: Bool
    public let isFavorite: Bool
    public let isScreenshot: Bool
    public let bytes: Int64?
    public let faces: Int?
    public let tags: Set<ContentTag>?
    public let fromCamera: Bool?
    public let kinds: Set<MediaKind>
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let hasLocation: Bool
    /// Seconds; 0 for photos.
    public let duration: Double

    public init(id: String, date: Date, isVideo: Bool, isFavorite: Bool, isScreenshot: Bool,
                bytes: Int64?, faces: Int?, tags: Set<ContentTag>?, fromCamera: Bool?,
                kinds: Set<MediaKind> = [], pixelWidth: Int = 0, pixelHeight: Int = 0,
                hasLocation: Bool = false, duration: Double = 0) {
        self.kinds = kinds
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.hasLocation = hasLocation
        self.duration = duration
        self.id = id
        self.date = date
        self.isVideo = isVideo
        self.isFavorite = isFavorite
        self.isScreenshot = isScreenshot
        self.bytes = bytes
        self.faces = faces
        self.tags = tags
        self.fromCamera = fromCamera
    }
}

/// A user-built filter + sort for the Expert tab.
public struct LabQuery: Codable, Hashable, Sendable {
    public enum Media: String, Codable, CaseIterable, Sendable { case both, photos, videos }
    public enum People: String, Codable, CaseIterable, Sendable { case any, with, without, group }
    public enum Source: String, Codable, CaseIterable, Sendable { case any, camera, saved, screenshots }
    public enum Sort: String, Codable, CaseIterable, Sendable { case newest, oldest, largest, smallest, random }
    public enum Orientation: String, Codable, CaseIterable, Sendable { case any, portrait, landscape, square }
    public enum Location: String, Codable, CaseIterable, Sendable { case any, with, without }
    public enum Length: String, Codable, CaseIterable, Sendable { case any, short, medium, long }

    public var media = Media.both
    public var people = People.any
    public var tags: Set<ContentTag> = []
    public var source = Source.any
    public var from: Date?
    public var to: Date?
    public var favoritesOnly = false
    public var minBytes: Int64 = 0
    public var includeReviewed = false
    public var sort = Sort.newest
    public var kinds: Set<MediaKind> = []
    public var orientation = Orientation.any
    public var location = Location.any
    /// Videos: short < 10 s, medium 10 s–1 min, long > 1 min.
    public var length = Length.any
    /// Under 2 megapixels: old phone photos, thumbnails, saved memes.
    public var lowResolution = false

    /// Limit to one Photos album (local identifier); nil = all photos.
    public var albumID: String?

    public static let lowResolutionPixels = 2_000_000

    public init() {}

    // Decode older saved queries that lack the newer fields.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        media = try c.decodeIfPresent(Media.self, forKey: .media) ?? .both
        people = try c.decodeIfPresent(People.self, forKey: .people) ?? .any
        tags = try c.decodeIfPresent(Set<ContentTag>.self, forKey: .tags) ?? []
        source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .any
        from = try c.decodeIfPresent(Date.self, forKey: .from)
        to = try c.decodeIfPresent(Date.self, forKey: .to)
        favoritesOnly = try c.decodeIfPresent(Bool.self, forKey: .favoritesOnly) ?? false
        minBytes = try c.decodeIfPresent(Int64.self, forKey: .minBytes) ?? 0
        includeReviewed = try c.decodeIfPresent(Bool.self, forKey: .includeReviewed) ?? false
        sort = try c.decodeIfPresent(Sort.self, forKey: .sort) ?? .newest
        kinds = try c.decodeIfPresent(Set<MediaKind>.self, forKey: .kinds) ?? []
        orientation = try c.decodeIfPresent(Orientation.self, forKey: .orientation) ?? .any
        location = try c.decodeIfPresent(Location.self, forKey: .location) ?? .any
        length = try c.decodeIfPresent(Length.self, forKey: .length) ?? .any
        lowResolution = try c.decodeIfPresent(Bool.self, forKey: .lowResolution) ?? false
        albumID = try c.decodeIfPresent(String.self, forKey: .albumID)
    }

    /// Short description for the deck title, e.g. "Pets · Oldest".
    public var summary: String {
        var parts: [String] = []
        if media != .both { parts.append(media == .photos ? "Photos" : "Videos") }
        switch people {
        case .with: parts.append("With people")
        case .without: parts.append("No people")
        case .group: parts.append("Groups")
        case .any: break
        }
        parts += tags.sorted().map { $0.title.components(separatedBy: " ").first ?? $0.title }
        parts += kinds.sorted().map(\.title)
        if source != .any { parts.append(source.rawValue.capitalized) }
        if orientation != .any { parts.append(orientation.rawValue.capitalized) }
        if location == .with { parts.append("With location") }
        if location == .without { parts.append("No location") }
        if length != .any { parts.append(length.rawValue.capitalized + " videos") }
        if lowResolution { parts.append("Low-res") }
        if favoritesOnly { parts.append("Favorites") }
        if parts.isEmpty { parts.append("Everything") }
        return parts.joined(separator: " · ")
    }
}

public enum LabEngine {
    public static let groupFaces = 3

    /// Filters and sorts `items`, returning ids in swipe order.
    public static func evaluate(_ items: [LabItem], query q: LabQuery, reviewed: Set<String>, seed: UInt64 = 0) -> [String] {
        var matched = items.filter { i in
            if !q.includeReviewed, reviewed.contains(i.id) { return false }
            switch q.media {
            case .photos: if i.isVideo { return false }
            case .videos: if !i.isVideo { return false }
            case .both: break
            }
            switch q.people {
            case .any: break
            case .with: guard let f = i.faces, f > 0 else { return false }
            case .without: guard let f = i.faces, f == 0 else { return false }
            case .group: guard let f = i.faces, f >= groupFaces else { return false }
            }
            if !q.tags.isEmpty {
                guard let tags = i.tags, !tags.isDisjoint(with: q.tags) else { return false }
            }
            switch q.source {
            case .any: break
            case .camera: if i.fromCamera != true || i.isScreenshot { return false }
            case .saved: if i.fromCamera != false && !i.isScreenshot { return false }
            case .screenshots: if !i.isScreenshot { return false }
            }
            if q.favoritesOnly, !i.isFavorite { return false }
            if q.minBytes > 0, (i.bytes ?? 0) < q.minBytes { return false }
            if let from = q.from, i.date < from { return false }
            if let to = q.to, i.date > to { return false }
            if !q.kinds.isEmpty, i.kinds.isDisjoint(with: q.kinds) { return false }
            switch q.orientation {
            case .any: break
            case .portrait: if i.pixelHeight <= i.pixelWidth || isSquare(i) { return false }
            case .landscape: if i.pixelWidth <= i.pixelHeight || isSquare(i) { return false }
            case .square: if !isSquare(i) { return false }
            }
            switch q.location {
            case .any: break
            case .with: if !i.hasLocation { return false }
            case .without: if i.hasLocation { return false }
            }
            if q.length != .any {
                guard i.isVideo else { return false }
                switch q.length {
                case .short: if i.duration >= 10 { return false }
                case .medium: if i.duration < 10 || i.duration > 60 { return false }
                case .long: if i.duration <= 60 { return false }
                case .any: break
                }
            }
            if q.lowResolution, i.pixelWidth * i.pixelHeight >= LabQuery.lowResolutionPixels { return false }
            return true
        }
        switch q.sort {
        case .newest: matched.sort { $0.date > $1.date }
        case .oldest: matched.sort { $0.date < $1.date }
        case .largest: matched.sort { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
        case .smallest: matched.sort { ($0.bytes ?? 0) < ($1.bytes ?? 0) }
        case .random:
            var rng = SplitMix(seed: seed == 0 ? UInt64.random(in: 1...UInt64.max) : seed)
            matched.shuffle(using: &rng)
        }
        return matched.map(\.id)
    }

    /// Within 3% of square (crop rounding).
    static func isSquare(_ i: LabItem) -> Bool {
        guard i.pixelWidth > 0, i.pixelHeight > 0 else { return false }
        let ratio = Double(i.pixelWidth) / Double(i.pixelHeight)
        return abs(ratio - 1) < 0.03
    }

    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
