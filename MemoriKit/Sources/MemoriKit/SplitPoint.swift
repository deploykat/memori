/// Where a video can be cut in two: each part must be at least `minPart` seconds.
public enum SplitPoint {
    public static let minPart = 0.5

    public static func canSplit(duration: Double) -> Bool {
        duration >= minPart * 2
    }

    public static func clamp(_ t: Double, duration: Double) -> Double {
        min(max(t, minPart), duration - minPart)
    }

    /// The two clips a cut at `cut` produces, covering the whole video.
    public static func ranges(cut: Double, duration: Double) -> [ClosedRange<Double>] {
        let c = clamp(cut, duration: duration)
        return [0...c, c...duration]
    }
}
