import Foundation

/// When to ask for an App Store rating: right after a satisfying clean-up, once per app version,
/// never on TestFlight (the prompt there isn't a real rating).
public enum ReviewPrompt {
    public static let minBytesFreed: Int64 = 100_000_000
    public static let minDeleted = 30

    public static func shouldAsk(bytesFreed: Int64, deleted: Int, isBeta: Bool,
                                 lastAskedVersion: String?, currentVersion: String) -> Bool {
        guard !isBeta, lastAskedVersion != currentVersion, deleted > 0 else { return false }
        return bytesFreed >= minBytesFreed || deleted >= minDeleted
    }
}
