import Foundation

/// Seed data. Holidays live in the database after first launch and can be edited in Settings.
public enum PublicHolidaySeed {
    public struct Entry: Sendable {
        public let year: Int, month: Int, day: Int
        public let name: String
        public let fromMinute: Int
    }

    /// South Australia, Dec 2026 – Dec 2027 (SafeWork SA list, Public Holidays Act 2023).
    public static let southAustralia: [Entry] = [
        .init(year: 2026, month: 12, day: 24, name: "Christmas Eve", fromMinute: 19 * 60),
        .init(year: 2026, month: 12, day: 25, name: "Christmas Day", fromMinute: 0),
        .init(year: 2026, month: 12, day: 26, name: "Proclamation Day", fromMinute: 0),
        .init(year: 2026, month: 12, day: 28, name: "Proclamation Day (additional)", fromMinute: 0),
        .init(year: 2026, month: 12, day: 31, name: "New Year's Eve", fromMinute: 19 * 60),
        .init(year: 2027, month: 1, day: 1, name: "New Year's Day", fromMinute: 0),
        .init(year: 2027, month: 1, day: 26, name: "Australia Day", fromMinute: 0),
        .init(year: 2027, month: 3, day: 8, name: "Adelaide Cup Day", fromMinute: 0),
        .init(year: 2027, month: 3, day: 26, name: "Good Friday", fromMinute: 0),
        .init(year: 2027, month: 3, day: 27, name: "Easter Saturday", fromMinute: 0),
        .init(year: 2027, month: 3, day: 28, name: "Easter Sunday", fromMinute: 0),
        .init(year: 2027, month: 3, day: 29, name: "Easter Monday", fromMinute: 0),
        .init(year: 2027, month: 4, day: 25, name: "Anzac Day", fromMinute: 0),
        .init(year: 2027, month: 6, day: 14, name: "King's Birthday", fromMinute: 0),
        .init(year: 2027, month: 10, day: 4, name: "Labour Day", fromMinute: 0),
        .init(year: 2027, month: 12, day: 24, name: "Christmas Eve", fromMinute: 19 * 60),
        .init(year: 2027, month: 12, day: 25, name: "Christmas Day", fromMinute: 0),
        .init(year: 2027, month: 12, day: 26, name: "Proclamation Day", fromMinute: 0),
        .init(year: 2027, month: 12, day: 27, name: "Christmas Day (additional)", fromMinute: 0),
        .init(year: 2027, month: 12, day: 28, name: "Proclamation Day (additional)", fromMinute: 0),
        .init(year: 2027, month: 12, day: 31, name: "New Year's Eve", fromMinute: 19 * 60),
    ]

    public static func inputs(_ entries: [Entry] = southAustralia, calendar: Calendar = .app) -> [HolidayInput] {
        entries.compactMap { e in
            calendar.date(from: DateComponents(year: e.year, month: e.month, day: e.day, hour: 12))
                .map { HolidayInput(date: $0, name: e.name, fromMinute: e.fromMinute) }
        }
    }
}
