import Foundation

public enum RelativeAge {
    /// "TODAY", "YESTERDAY", "4 DAYS AGO", "2 WEEKS AGO", "3 MONTHS AGO", "1 YEAR AGO".
    public static func label(for date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let start = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        switch days {
        case ..<1: return "TODAY"
        case 1: return "YESTERDAY"
        case 2..<7: return "\(days) DAYS AGO"
        case 7..<30: return plural(days / 7, "WEEK")
        default:
            let c = calendar.dateComponents([.month, .year], from: start, to: today)
            if let y = c.year, y >= 1 { return plural(y, "YEAR") }
            return plural(max(1, c.month ?? 1), "MONTH")
        }
    }

    private static func plural(_ n: Int, _ unit: String) -> String {
        "\(n) \(unit)\(n == 1 ? "" : "S") AGO"
    }
}
