import AVFoundation
import Photos
import Foundation
import MemoriKit
import UIKit

/// UserDefaults keys for settings read outside of SwiftUI views.
nonisolated enum SettingKey {
    static let showFileSizes = "showFileSizes"
    /// Trash size pill: false = in the deck header's progress line, true = small strip above the photo.
    static let trashAbovePhoto = "trashAbovePhoto"
    static let respectSilentMode = "respectSilentMode"
    static let appearance = "appearance"
    /// Pure-black dark backgrounds (AMOLED), on top of any appearance.
    static let amoled = "appearance.amoled"
    /// Home → Categories expanded (all tiles) or collapsed (first four).
    static let homeCategoriesOpen = "home.categoriesOpen"
    static let theme = "theme"
    static let mediaFilter = "mediaFilter"
    static let haptics = "haptics"
    static let effects = "effects"
    static let shareCaption = "share.caption"
    static let shareCaptionDetail = "share.captionDetail"
    /// Cached Supporter Pack entitlement so the gate holds offline (see SupporterStore).
    static let supporterOwned = "supporter.owned"
    /// Set at launch from `AppTransaction.environment`: true on TestFlight (sandbox), which unlocks the pack for free.
    static let betaBuild = "supporter.betaBuild"
    /// App version the App Store rating prompt was last asked in (asked at most once per version).
    static let reviewAskedVersion = "review.askedVersion"
}

extension UserDefaults {
    /// Reads a Bool setting that defaults to `true` when never set
    /// (and understands "YES"/"NO" strings from launch arguments).
    func bool(forKey key: String, default fallback: Bool) -> Bool {
        object(forKey: key) == nil ? fallback : bool(forKey: key)
    }
}

enum AppAudio {
    /// Off by default: videos play with sound even when the silent switch is on. Opting in mutes them (ambient).
    static func configure() {
        let respect = UserDefaults.standard.bool(forKey: SettingKey.respectSilentMode, default: false)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(respect ? .ambient : .playback, options: [.mixWithOthers])
        try? session.setActive(true)
    }
}

/// Light / dark choice. `system` ("Auto") follows iOS. AMOLED (pure black in dark mode) is a separate switch,
/// `SettingKey.amoled`; an old saved "amoled" value is migrated to dark + that switch at launch.
nonisolated enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Which media the mixed decks (months, Random, Recents, On This Day) show.
nonisolated enum MediaFilter: String, CaseIterable, Identifiable {
    case photos, videos, both

    var id: String { rawValue }
    var title: String {
        switch self {
        case .photos: "Photos"
        case .videos: "Videos"
        case .both: "Both"
        }
    }

    /// What the user picked in Settings (not gated).
    static var stored: MediaFilter {
        MediaFilter(rawValue: UserDefaults.standard.string(forKey: SettingKey.mediaFilter) ?? "") ?? .both
    }

    /// What the decks actually use: photos only unless the Supporter Pack is owned.
    static var current: MediaFilter { effective(stored: stored, isSupporter: SupporterStore.cachedHasVideos) }

    static func effective(stored: MediaFilter, isSupporter: Bool) -> MediaFilter {
        MediaFilter(rawValue: effectiveFilter(stored: MediaGate(rawValue: stored.rawValue) ?? .both, isSupporter: isSupporter).rawValue) ?? .photos
    }

    /// `base` AND the media-type restriction (if any).
    func predicate(and base: NSPredicate? = nil) -> NSPredicate? {
        let type: NSPredicate? = switch self {
        case .both: nil
        case .photos: NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        case .videos: NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        }
        let parts = [base, type].compactMap { $0 }
        return parts.count > 1 ? NSCompoundPredicate(andPredicateWithSubpredicates: parts) : parts.first
    }
}
