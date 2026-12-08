import UIKit

extension Notification.Name {
    /// Posted when the phone is shaken (any screen); the swipe deck listens to undo the last swipe.
    static let deviceDidShake = Notification.Name("memori.deviceDidShake")
}

/// SwiftUI has no shake API: shake motion events end up at the window, which reposts them as a notification.
extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}

enum Shake {
    /// True while a sheet or alert covers the app, so a shake shouldn't act on the screen underneath.
    static var isCovered: Bool {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.keyWindow?.rootViewController?.presentedViewController != nil
    }
}
