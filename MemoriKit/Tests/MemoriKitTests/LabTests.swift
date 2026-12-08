import Foundation
import Testing
@testable import MemoriKit

@Suite struct LabTests {
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    func item(_ id: String, day: Int, video: Bool = false, fav: Bool = false, shot: Bool = false, bytes: Int64? = 1_000,
              faces: Int? = 0, tags: Set<ContentTag>? = [], camera: Bool? = true) -> LabItem {
        LabItem(id: id, date: t0.addingTimeInterval(Double(day) * 86_400), isVideo: video, isFavorite: fav, isScreenshot: shot,
                bytes: bytes, faces: faces, tags: tags, fromCamera: camera)
    }

    var library: [LabItem] {
        [
            item("dog", day: 1, tags: [.pets]),
            item("lunch", day: 2, tags: [.food], camera: false),
            item("family", day: 3, faces: 4),
            item("selfie", day: 4, fav: true, faces: 1),
            item("clip", day: 5, video: true, bytes: 50_000_000, faces: nil, tags: nil),
            item("shot", day: 6, shot: true, camera: false),
        ]
    }

    @Test func defaultsReturnEverythingNewestFirst() {
        let ids = LabEngine.evaluate(library, query: LabQuery(), reviewed: [])
        #expect(ids == ["shot", "clip", "selfie", "family", "lunch", "dog"])
    }

    @Test func sortOldestLargestSmallest() {
        var q = LabQuery()
        q.sort = .oldest
        #expect(LabEngine.evaluate(library, query: q, reviewed: []).first == "dog")
        q.sort = .largest
        #expect(LabEngine.evaluate(library, query: q, reviewed: []).first == "clip")
        q.sort = .smallest
        #expect(LabEngine.evaluate(library, query: q, reviewed: []).last == "clip")
    }

    @Test func mediaAndPeopleFilters() {
        var q = LabQuery()
        q.media = .videos
        #expect(LabEngine.evaluate(library, query: q, reviewed: []) == ["clip"])
        q = LabQuery()
        q.people = .group
        #expect(LabEngine.evaluate(library, query: q, reviewed: []) == ["family"])
        q.people = .with
        #expect(Set(LabEngine.evaluate(library, query: q, reviewed: [])) == ["family", "selfie"])
        q.people = .without
        // Unanalysed items (faces == nil) are left out of people filters.
        #expect(!LabEngine.evaluate(library, query: q, reviewed: []).contains("clip"))
    }

    @Test func tagsAreAnyOf() {
        var q = LabQuery()
        q.tags = [.pets, .food]
        #expect(Set(LabEngine.evaluate(library, query: q, reviewed: [])) == ["dog", "lunch"])
    }

    @Test func sourceFavoritesSizeDateAndReviewed() {
        var q = LabQuery()
        q.source = .saved
        #expect(Set(LabEngine.evaluate(library, query: q, reviewed: [])) == ["lunch", "shot"])
        q = LabQuery()
        q.source = .screenshots
        #expect(LabEngine.evaluate(library, query: q, reviewed: []) == ["shot"])
        q = LabQuery()
        q.favoritesOnly = true
        #expect(LabEngine.evaluate(library, query: q, reviewed: []) == ["selfie"])
        q = LabQuery()
        q.minBytes = 10_000_000
        #expect(LabEngine.evaluate(library, query: q, reviewed: []) == ["clip"])
        q = LabQuery()
        q.from = t0.addingTimeInterval(2 * 86_400)
        q.to = t0.addingTimeInterval(3 * 86_400)
        #expect(Set(LabEngine.evaluate(library, query: q, reviewed: [])) == ["lunch", "family"])
        q = LabQuery()
        #expect(!LabEngine.evaluate(library, query: q, reviewed: ["dog"]).contains("dog"))
        q.includeReviewed = true
        #expect(LabEngine.evaluate(library, query: q, reviewed: ["dog"]).contains("dog"))
    }

    @Test func contentTagsFromClassifierLabels() {
        #expect(ContentTag.tags(fromLabels: ["dog", "outdoor"]) == [.pets])
        #expect(ContentTag.tags(fromLabels: ["dessert", "sky", "car"]) == [.food, .nature, .vehicles])
        #expect(ContentTag.tags(fromLabels: ["receipt"]) == [.documents])
        #expect(ContentTag.tags(fromLabels: []) == [])
    }

    @Test func queryRoundTripsAndDescribesItself() throws {
        var q = LabQuery()
        q.tags = [.pets]
        q.sort = .oldest
        let back = try JSONDecoder().decode(LabQuery.self, from: JSONEncoder().encode(q))
        #expect(back == q)
        #expect(q.summary.contains("Pets"))
    }

    func shaped(_ id: String, w: Int, h: Int, kinds: Set<MediaKind> = [], loc: Bool = false, video: Double? = nil) -> LabItem {
        LabItem(id: id, date: t0, isVideo: video != nil, isFavorite: false, isScreenshot: false, bytes: 1, faces: 0, tags: [],
                fromCamera: true, kinds: kinds, pixelWidth: w, pixelHeight: h, hasLocation: loc, duration: video ?? 0)
    }

    var shapes: [LabItem] {
        [
            shaped("tall", w: 3024, h: 4032, kinds: [.live, .portrait], loc: true),
            shaped("wide", w: 4032, h: 3024, kinds: [.panorama]),
            shaped("square", w: 1000, h: 1010, kinds: [.edited]),
            shaped("meme", w: 640, h: 800),
            shaped("quick", w: 1920, h: 1080, video: 4),
            shaped("talk", w: 1920, h: 1080, kinds: [.sloMo], video: 30),
            shaped("movie", w: 1920, h: 1080, video: 300),
        ]
    }

    func ids(_ q: LabQuery) -> Set<String> { Set(LabEngine.evaluate(shapes, query: q, reviewed: [])) }

    @Test func kindsAreAnyOf() {
        var q = LabQuery()
        q.kinds = [.live, .panorama]
        #expect(ids(q) == ["tall", "wide"])
        q.kinds = [.sloMo]
        #expect(ids(q) == ["talk"])
    }

    @Test func orientation() {
        var q = LabQuery()
        q.orientation = .portrait
        #expect(ids(q) == ["tall", "meme"])
        q.orientation = .square
        #expect(ids(q) == ["square"])
        q.orientation = .landscape
        #expect(ids(q) == ["wide", "quick", "talk", "movie"])
    }

    @Test func locationAndLowResolution() {
        var q = LabQuery()
        q.location = .with
        #expect(ids(q) == ["tall"])
        q = LabQuery()
        q.lowResolution = true
        #expect(ids(q) == ["square", "meme"])
    }

    @Test func videoLengthOnlyMatchesVideos() {
        var q = LabQuery()
        q.length = .short
        #expect(ids(q) == ["quick"])
        q.length = .medium
        #expect(ids(q) == ["talk"])
        q.length = .long
        #expect(ids(q) == ["movie"])
    }

    @Test func oldSavedQueriesStillDecode() throws {
        let old = #"{"media":"photos","people":"any","tags":[],"source":"any","favoritesOnly":false,"minBytes":0,"includeReviewed":false,"sort":"oldest"}"#
        let q = try JSONDecoder().decode(LabQuery.self, from: Data(old.utf8))
        #expect(q.media == .photos && q.sort == .oldest && q.kinds.isEmpty && q.orientation == .any)
    }

    @Test func oldQueryWithoutAlbumIDDecodes() throws {
        let q = try JSONDecoder().decode(LabQuery.self, from: Data(#"{"media":"photos","sort":"oldest"}"#.utf8))
        #expect(q.albumID == nil)
        #expect(q.media == .photos)
    }

    @Test func albumIDRoundTrips() throws {
        var q = LabQuery()
        q.albumID = "ABC/L0/001"
        let back = try JSONDecoder().decode(LabQuery.self, from: JSONEncoder().encode(q))
        #expect(back.albumID == "ABC/L0/001")
        #expect(back == q)
    }
}
