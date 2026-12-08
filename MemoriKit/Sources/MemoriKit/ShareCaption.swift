import Foundation

/// The text attached when sharing a photo or video: "Shared from Memori · 3 years ago".
public enum ShareCaption {
    public static let base = "Shared from Memori"

    /// What goes after the dot.
    public enum Detail: String, CaseIterable, Identifiable, Sendable {
        case howLongAgo, date, place, nothing

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .howLongAgo: "How long ago"
            case .date: "Date"
            case .place: "Place"
            case .nothing: "Nothing"
            }
        }
    }

    /// Place falls back to the date when there's no place; any detail without a date falls back to the base.
    public static func text(detail: Detail, date: Date?, place: String?, now: Date = .now,
                            calendar: Calendar = .current) -> String {
        switch detail {
        case .nothing:
            return base
        case .place:
            if let place = place?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                return "\(base) · \(place)"
            }
            return text(detail: .date, date: date, place: nil, now: now, calendar: calendar)
        case .howLongAgo:
            guard let date else { return base }
            return "\(base) · \(RelativeAge.label(for: date, now: now, calendar: calendar).lowercased())"
        case .date:
            guard let date else { return base }
            return "\(base) · \(monthYear(date, calendar: calendar))"
        }
    }

    /// "March 2017", always in English to match the rest of the app.
    static func monthYear(_ date: Date, calendar: Calendar) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "LLLL yyyy"
        return f.string(from: date)
    }
}
