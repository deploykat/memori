import Foundation

/// Background scans pause in Low Power Mode or when the phone runs hot, and resume on their own.
@Observable
final class ScanGate {
    private(set) var allowed = ScanGate.isAllowedNow
    private var observers: [NSObjectProtocol] = []

    nonisolated static var isAllowedNow: Bool {
        let info = ProcessInfo.processInfo
        return !info.isLowPowerModeEnabled && info.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
    }

    init() {
        let center = NotificationCenter.default
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.allowed = ScanGate.isAllowedNow }
            })
        }
    }
}
