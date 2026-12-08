import CoreHaptics
import UIKit

/// Pre-warmed generators so feedback lands on the same frame as the gesture.
/// Everything is silent when Settings → Vibration is off.
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let notify = UINotificationFeedbackGenerator()
    private static var engine: CHHapticEngine?

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: SettingKey.haptics, default: true) }

    static func prepare() {
        guard isEnabled else { return }
        light.prepare()
        medium.prepare()
        rigid.prepare()
    }

    static func threshold() { guard isEnabled else { return }; light.impactOccurred(intensity: 0.7); light.prepare() }
    static func keep() { guard isEnabled else { return }; medium.impactOccurred(); medium.prepare() }
    static func delete() { guard isEnabled else { return }; rigid.impactOccurred(); rigid.prepare() }
    static func success() { guard isEnabled else { return }; notify.notificationOccurred(.success) }
    static func warning() { guard isEnabled else { return }; notify.notificationOccurred(.warning) }
    static func undo() { guard isEnabled else { return }; light.impactOccurred(intensity: 0.4) }

    /// A hit followed by a fading rumble, played while the freed-space number counts up.
    static func deleteConfirmed(duration: TimeInterval = 1.0) {
        guard isEnabled else { return }
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            notify.notificationOccurred(.success)
            return
        }
        if engine == nil {
            engine = try? CHHapticEngine()
            engine?.isAutoShutdownEnabled = true
        }
        guard let engine else { return }
        try? engine.start()
        let hit = CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: 1), .init(parameterID: .hapticSharpness, value: 0.5),
        ], relativeTime: 0)
        let rumble = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: 0.8), .init(parameterID: .hapticSharpness, value: 0.2),
        ], relativeTime: 0.03, duration: duration)
        let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 1), .init(relativeTime: duration * 0.6, value: 0.5), .init(relativeTime: duration, value: 0),
        ], relativeTime: 0.03)
        guard let pattern = try? CHHapticPattern(events: [hit, rumble], parameterCurves: [fade]),
              let player = try? engine.makePlayer(with: pattern) else { return }
        try? player.start(atTime: CHHapticTimeImmediate)
    }
}
