import Foundation

/// Which media the mixed decks show. Raw values match the app's `MediaFilter`.
public enum MediaGate: String, CaseIterable, Sendable { case photos, videos, both }

/// The free tier swipes photos only; the Supporter Pack unlocks videos.
public func effectiveFilter(stored: MediaGate, isSupporter: Bool) -> MediaGate {
    isSupporter ? stored : .photos
}
