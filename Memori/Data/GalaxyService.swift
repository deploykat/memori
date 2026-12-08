import Foundation
import MemoriKit
#if CLOUDKIT
import CloudKit
#endif

/// The shared supporter list behind the Memori galaxy.
///
/// Every CloudKit call lives inside `#if CLOUDKIT`: touching `CKContainer` without the iCloud entitlement crashes at
/// runtime. project.yml turns the flag on together with the entitlement for container `iCloud.com.deploykat.memori`.
/// Without the flag this is the local fallback: your own star, saved in UserDefaults (the Memori centre star is drawn
/// by the view). With the flag, any CloudKit error (no iCloud account, offline) drops back to the same local behaviour.
///
/// Public database schema and security roles: docs/cloudkit.md.
/// - `Supporter`: `name` String, `hidden` Int64 (legacy, always 0), `proof` String (App Store signed transaction, see
///   `PurchaseProof`); queryable `recordName`, sortable `creationDate`.
/// - `HiddenSupporter`: no fields, named after the hidden `Supporter` record; only the developer can create it.
/// - `Report`: `supporter` Reference -> Supporter.
@MainActor
final class GalaxyService {
    static let shared = GalaxyService()
    nonisolated static let containerID = "iCloud.com.deploykat.memori"

    #if CLOUDKIT
    static let usesCloudKit = true
    #else
    static let usesCloudKit = false
    #endif

    private enum Key {
        static let name = "galaxy.myName"
        static let record = "galaxy.myRecord"
        static let hidden = "galaxy.hiddenRecords"
        static let banned = "galaxy.bannedRecords"
    }
    private let defaults = UserDefaults.standard
    private static let localRecord = "local"

    var myName: String? { defaults.string(forKey: Key.name) }
    private var myRecord: String? { defaults.string(forKey: Key.record) }
    private var hidden: Set<String> { Set(defaults.stringArray(forKey: Key.hidden) ?? []) }

    /// The galaxy to draw. Join index = position in the creation-ordered list, hidden stars still hold their place.
    func load() async -> [Supporter] {
        #if CLOUDKIT
        if let list = try? await fetchRemote() {
            return list
        }
        #endif
        return localList()
    }

    /// Saves your star under an already validated name. Falls back to a local-only star when CloudKit is unavailable.
    func join(name: String, nextIndex: Int) async -> Supporter {
        defaults.set(name, forKey: Key.name)
        #if CLOUDKIT
        if let recordName = try? await saveRemote(name: name) {
            defaults.set(recordName, forKey: Key.record)
            return Supporter(id: nextIndex, name: name, isMe: true, recordName: recordName)
        }
        #endif
        defaults.set(Self.localRecord, forKey: Key.record)
        return Supporter(id: nextIndex, name: name, isMe: true, recordName: Self.localRecord)
    }

    /// Hides the star on this phone and, with CloudKit, files a `Report` for the owner to review.
    func report(_ star: Supporter) async {
        guard let recordName = star.recordName, !star.isMe else { return }
        defaults.set(Array(hidden.union([recordName])), forKey: Key.hidden)
        #if CLOUDKIT
        try? await reportRemote(recordName: recordName)
        #endif
    }

    private func localList() -> [Supporter] {
        guard let name = myName else { return [] }
        return [Supporter(id: 0, name: name, isMe: true, recordName: myRecord ?? Self.localRecord)]
    }

    #if CLOUDKIT
    /// Each star carries a ~3 KB purchase proof: 1,000 stars is about 3 MB.
    private static let maxStars = 1000
    /// Hard stop on pages (400 records each), so a flood of records without a valid purchase can't make the download
    /// endless. Stars are oldest first: a flood can only push out stars that join after it.
    private static let maxPages = 8
    private var database: CKDatabase { CKContainer(identifier: Self.containerID).publicCloudDatabase }

    /// Stars count only with a valid purchase proof. Production builds accept App Store purchases only; TestFlight and
    /// development builds (sandbox receipt) also accept sandbox purchases so testers can see each other.
    private static let environments: Set<String> =
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? ["Production", "Sandbox"] : ["Production"]

    private func fetchRemote() async throws -> [Supporter] {
        // A star saved while offline gets uploaded on the next successful launch.
        if let name = myName, myRecord == nil || myRecord == Self.localRecord,
           let recordName = try? await saveRemote(name: name) {
            defaults.set(recordName, forKey: Key.record)
        }
        // Every star, hidden ones too: they keep their purchase, so a copy of their (public) proof stays hidden.
        let query = CKQuery(recordType: "Supporter", predicate: NSPredicate(value: true))
        query.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        var rows: [GalaxyRecord] = []
        var ids: [String: String] = [:]
        var valid = 0
        var pages = 0
        var page = try await database.records(matching: query, resultsLimit: 400)
        while true {
            pages += 1
            let batch = page.matchResults.compactMap { try? $0.1.get() }.map(Self.row)
            let found = await Self.purchaseIDs(batch.compactMap(\.proof), environments: Self.environments)
            ids.merge(found) { a, _ in a }
            valid += batch.count { $0.proof.flatMap { found[$0] } != nil }
            rows += batch
            // Cap on stars with a valid purchase, not on downloaded records: the public database is writable by
            // anyone with the app, and junk records must not crowd real stars out.
            guard valid < Self.maxStars, pages < Self.maxPages, let cursor = page.queryCursor else { break }
            page = try await database.records(continuingMatchFrom: cursor, resultsLimit: 400)
        }
        let mine = myRecord
        // Past the cap your own star would drop out: fetch it by id and put it at the end.
        if let mine, mine != Self.localRecord, !rows.contains(where: { $0.recordName == mine }),
           let own = try? await database.record(for: CKRecord.ID(recordName: mine)) {
            let row = Self.row(own)
            ids.merge(await Self.purchaseIDs(row.proof.map { [$0] } ?? [], environments: Self.environments)) { a, _ in a }
            rows.append(row)
        }
        let banned = await bannedRecords()
        let stars = GalaxyList.visible(rows, mine: mine, hidden: hidden, banned: banned) { ids[$0] }
        return stars.map { Supporter(id: $0.index, name: $0.name, isMe: $0.isMe, recordName: $0.recordName) }
    }

    /// Stars the developer hid: `HiddenSupporter` records named after the `Supporter` record. Only the developer can
    /// create them (security roles in docs/cloudkit.md). If they can't be read, the last list read is used.
    private func bannedRecords() async -> Set<String> {
        let cached = Set(defaults.stringArray(forKey: Key.banned) ?? [])
        let query = CKQuery(recordType: "HiddenSupporter", predicate: NSPredicate(value: true))
        var names = Set<String>()
        do {
            var page = try await database.records(matching: query, desiredKeys: [], resultsLimit: 400)
            for _ in 0..<Self.maxPages {
                for (id, _) in page.matchResults { names.insert(id.recordName) }
                guard let cursor = page.queryCursor else { break }
                page = try await database.records(continuingMatchFrom: cursor, desiredKeys: [], resultsLimit: 400)
            }
        } catch {
            return cached
        }
        defaults.set(Array(names), forKey: Key.banned)
        return names
    }

    private static func row(_ r: CKRecord) -> GalaxyRecord {
        GalaxyRecord(recordName: r.recordID.recordName, name: r["name"] as? String, proof: r["proof"] as? String,
                     edited: wasEdited(r))
    }

    /// Records are never changed by the app after they are saved; allow a little clock slack between the two dates.
    private static func wasEdited(_ r: CKRecord) -> Bool {
        guard let created = r.creationDate, let modified = r.modificationDate else { return false }
        return modified.timeIntervalSince(created) > 5
    }

    /// Proof → original transaction id, for proofs that are valid and accepted.
    /// Signature checks cost about a millisecond each: run them off the main thread.
    @concurrent
    private nonisolated static func purchaseIDs(_ proofs: [String], environments: Set<String>) async -> [String: String] {
        var ids: [String: String] = [:]
        for proof in proofs where ids[proof] == nil {
            guard let claims = PurchaseProof.verify(proof),
                  PurchaseProof.accepts(claims, bundleID: "com.deploykat.memori", productID: SupporterStore.productID,
                                        environments: environments)
            else { continue }
            ids[proof] = claims.originalTransactionID
        }
        return ids
    }

    private func saveRemote(name: String) async throws -> String {
        let record = CKRecord(recordType: "Supporter")
        record["name"] = name as CKRecordValue
        record["hidden"] = 0 as CKRecordValue
        if let proof = await SupporterStore.purchaseProof() { record["proof"] = proof as CKRecordValue }
        return try await database.save(record).recordID.recordName
    }

    private func reportRemote(recordName: String) async throws {
        let report = CKRecord(recordType: "Report")
        report["supporter"] = CKRecord.Reference(recordID: CKRecord.ID(recordName: recordName), action: .none)
        _ = try await database.save(report)
    }
    #endif
}
