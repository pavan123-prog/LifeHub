import Foundation

public extension Decimal {
    /// Rounds to `scale` decimal places. `.plain` rounds half away from zero (5 rounds up).
    func roundedTo(_ scale: Int = 2, _ mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, mode)
        return result
    }

    var asDouble: Double { NSDecimalNumber(decimal: self).doubleValue }
    var asInt: Int { NSDecimalNumber(decimal: self).intValue }

    /// Whole dollars (cents dropped), as used by ATO withholding formulas.
    var wholeDollars: Decimal { roundedTo(0, .down) }

    init(minutes: Int) { self = Decimal(minutes) / 60 }
}

public enum AUD {
    public static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: "en_AU")
        f.currencyCode = "AUD"
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = 2
        return f
    }()

    public static func string(_ value: Decimal) -> String {
        formatter.string(from: NSDecimalNumber(decimal: value)) ?? "$\(value)"
    }

    /// Short form without cents for large dashboard figures.
    public static func short(_ value: Decimal) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: "en_AU")
        f.currencyCode = "AUD"
        f.maximumFractionDigits = abs(value) >= 1000 ? 0 : 2
        f.minimumFractionDigits = abs(value) >= 1000 ? 0 : 2
        return f.string(from: NSDecimalNumber(decimal: value)) ?? "$\(value)"
    }
}

public enum HoursFormat {
    public static func string(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if m == 0 { return "\(h)h" }
        return "\(h)h \(m)m"
    }

    public static func decimal(_ hours: Decimal) -> String {
        let f = NumberFormatter()
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = 0
        return (f.string(from: NSDecimalNumber(decimal: hours)) ?? "\(hours)") + " hrs"
    }
}

public extension TimeZone {
    static let adelaide = TimeZone(identifier: "Australia/Adelaide")!
}

public extension Calendar {
    /// The calendar the app uses: device time zone, weeks start on Monday (Woolworths pay weeks).
    static var app: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = Locale(identifier: "en_AU")
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }

    func startOfWeek(for date: Date) -> Date {
        dateInterval(of: .weekOfYear, for: date)?.start ?? startOfDay(for: date)
    }

    static func adelaide() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .adelaide
        c.locale = Locale(identifier: "en_AU")
        c.firstWeekday = 2 // Monday
        return c
    }
}
