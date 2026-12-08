import Foundation
import os

/// Timing probes for the performance pass. Logs "perf <name> <ms>" in DEBUG builds; no-ops in Release.
nonisolated enum Perf {
    static let log = Logger(subsystem: "com.deploykat.memori", category: "perf")
    /// Set when the app starts constructing itself, for "time to first screen".
    nonisolated(unsafe) static var launchStart = Date()
    /// "Since launch" marks already logged: Home's onAppear also fires on every return from a deck.
    nonisolated(unsafe) private static var launchMarks: Set<String> = []

    @discardableResult
    static func measure<T>(_ name: String, _ body: () throws -> T) rethrows -> T {
        #if DEBUG
        let start = DispatchTime.now()
        defer { report(name, since: start) }
        #endif
        return try body()
    }

    @discardableResult
    static func measure<T>(_ name: String, _ body: () async throws -> T) async rethrows -> T {
        #if DEBUG
        let start = DispatchTime.now()
        defer { report(name, since: start) }
        #endif
        return try await body()
    }

    static func mark(_ name: String, sinceLaunch: Bool = false) {
        #if DEBUG
        if sinceLaunch, launchMarks.insert(name).inserted {
            log.notice("perf \(name, privacy: .public) \(Int(Date().timeIntervalSince(launchStart) * 1000), privacy: .public)ms")
        }
        #endif
    }

    #if DEBUG
    private static func report(_ name: String, since start: DispatchTime) {
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
        log.notice("perf \(name, privacy: .public) \(String(format: "%.1f", ms), privacy: .public)ms")
    }
    #endif
}
