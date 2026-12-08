import Foundation

/// `memori://` deep links (the Supporters galaxy is reachable from outside the app).
public enum CrossPromo {
    /// Where a `memori://` link leads.
    public enum Route: Equatable, Sendable {
        /// Just bring the app forward.
        case home
        /// The Supporters galaxy.
        case galaxy
    }

    /// `memori://galaxy` (or `memori:///galaxy`) opens the galaxy; any other `memori://` link only opens the app.
    /// Links with another scheme return nil.
    public static func route(for url: URL) -> Route? {
        guard url.scheme?.lowercased() == "memori" else { return nil }
        let host = url.host()?.lowercased() ?? ""
        let first = url.pathComponents.first(where: { $0 != "/" })?.lowercased() ?? ""
        return host == "galaxy" || (host.isEmpty && first == "galaxy") ? .galaxy : .home
    }
}
