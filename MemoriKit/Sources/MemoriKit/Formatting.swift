import Foundation

public enum Bytes {
    public static func format(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false // "0 KB", not "Zero KB"
        return f.string(fromByteCount: bytes)
    }

    /// Number and unit separately, e.g. ("758.8", "MB"), for big-number displays.
    public static func parts(_ bytes: Int64) -> (number: String, unit: String) {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        f.includesUnit = false
        let number = f.string(fromByteCount: bytes)
        f.includesUnit = true
        f.includesCount = false
        return (number, f.string(fromByteCount: bytes))
    }
}
