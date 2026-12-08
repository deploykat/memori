import Foundation

/// One `Supporter` record as read from the CloudKit public database (oldest first).
public struct GalaxyRecord: Sendable, Equatable {
    public let recordName: String
    public let name: String?
    public let proof: String?
    /// Changed after it was created. A proof only counts when it was there from the start: otherwise someone could
    /// make an early empty record and later paste another supporter's proof into it to take their place.
    public let edited: Bool
    public init(recordName: String, name: String?, proof: String?, edited: Bool = false) {
        self.recordName = recordName; self.name = name; self.proof = proof; self.edited = edited
    }
}

/// One star to draw. `index` is the join number: position among the stars that carry a valid purchase.
public struct GalaxyStar: Sendable, Equatable {
    public let index: Int
    public let recordName: String
    public let name: String
    public let isMe: Bool
}

public enum GalaxyList {
    /// Keeps only stars backed by a purchase, one per purchase (the earliest record wins, so copying someone's proof onto
    /// a new record does nothing). Your own star always shows. Stars you reported keep their number but are not drawn.
    ///
    /// `banned`: Supporter records the developer hid, from the developer-only `HiddenSupporter` type (supporters can't
    /// write it). A banned star still owns its purchase, so a copy of its public proof stays hidden too, but it is not
    /// drawn and takes no number. Any other record edited after it was created (a pasted proof) never counts.
    /// - Parameter purchaseID: the original transaction id when the proof is valid and accepted, else nil.
    public static func visible(_ records: [GalaxyRecord], mine: String?, hidden: Set<String>, banned: Set<String> = [],
                               purchaseID: (String) -> String?) -> [GalaxyStar] {
        var seen = Set<String>()
        var stars: [GalaxyStar] = []
        for r in records {
            let isMe = r.recordName == mine
            let isBanned = banned.contains(r.recordName)
            // A banned record's proof counts even when edited (old `hidden` = 1 hides edited the record): the ban comes
            // from the developer, so its purchase stays taken and copies of it stay hidden.
            if !r.edited || isBanned, let proof = r.proof, let id = purchaseID(proof) {
                guard seen.insert(id).inserted || isMe else { continue }
            } else if !isMe {
                continue
            }
            if isBanned && !isMe { continue }
            stars.append(GalaxyStar(index: stars.count, recordName: r.recordName, name: StarName.display(r.name), isMe: isMe))
        }
        return stars.filter { !hidden.contains($0.recordName) || $0.isMe }
    }
}
