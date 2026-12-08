import Testing
@testable import MemoriKit

@Suite struct PeopleClassifierTests {
    typealias D = PeopleClassifier.Detection

    @Test func nothingDetectedMeansNoPeople() {
        #expect(!PeopleClassifier.hasPeople(faces: [], humans: []))
    }

    @Test func confidentFaceMeansPeople() {
        #expect(PeopleClassifier.hasPeople(faces: [D(confidence: 0.9, area: 0.03)], humans: []))
    }

    @Test func confidentBodyWithoutFaceMeansPeople() {
        // Someone facing away from the camera
        #expect(PeopleClassifier.hasPeople(faces: [], humans: [D(confidence: 0.85, area: 0.12)]))
    }

    @Test func lowConfidenceIsIgnored() {
        #expect(!PeopleClassifier.hasPeople(faces: [D(confidence: 0.3, area: 0.05)], humans: [D(confidence: 0.4, area: 0.2)]))
    }

    @Test func specksAreIgnored() {
        // Tiny detections on a 512 px thumbnail are mostly texture noise.
        #expect(!PeopleClassifier.hasPeople(faces: [D(confidence: 0.95, area: 0.0003)], humans: []))
    }
}

@Suite struct ScanStateTests {
    @Test func storesProgressAndResumes() throws {
        var s = PeopleScanProgress(total: 10)
        s.record(["a", "b"], withoutPeople: ["b"])
        #expect(s.scanned == 2)
        #expect(s.fraction == 0.2)
        #expect(!s.isComplete)
        s.record(Array(repeating: "x", count: 8), withoutPeople: [])
        #expect(s.isComplete)
    }
}

@Suite struct PhotoTraitsTests {
    @Test func lowQualityIsBadScoreButNotADocument() {
        #expect(PhotoTraits(quality: -0.4, isUtility: false, fromCamera: true).isLowQuality)
        #expect(!PhotoTraits(quality: -0.4, isUtility: true, fromCamera: true).isLowQuality)
        #expect(!PhotoTraits(quality: -0.25, isUtility: false, fromCamera: true).isLowQuality)
        #expect(!PhotoTraits(quality: nil, isUtility: nil, fromCamera: nil).isLowQuality)
    }

    @Test func documentsAndSavedImages() {
        #expect(PhotoTraits(quality: 0.1, isUtility: true, fromCamera: true).isDocument)
        #expect(PhotoTraits(quality: 0.5, isUtility: false, fromCamera: false).isSavedFromApp)
        #expect(!PhotoTraits(quality: 0.5, isUtility: false, fromCamera: nil).isSavedFromApp) // unknown ≠ saved
    }
}
