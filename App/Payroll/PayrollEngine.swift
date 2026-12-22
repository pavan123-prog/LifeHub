import Foundation

public struct ShiftInput: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var start: Date
    public var end: Date
    public var unpaidBreakMinutes: Int
    /// When the unpaid break started. nil = taken from the middle of the shift.
    public var breakStart: Date?

    public init(id: UUID = UUID(), start: Date, end: Date, unpaidBreakMinutes: Int = 0, breakStart: Date? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.unpaidBreakMinutes = unpaidBreakMinutes
        self.breakStart = breakStart
    }
}

public struct HolidayInput: Hashable, Sendable {
    public var date: Date
    public var name: String
    /// Minute of the day the holiday starts (0 = whole day, 1140 = from 7pm).
    public var fromMinute: Int

    public init(date: Date, name: String, fromMinute: Int = 0) {
        self.date = date
        self.name = name
        self.fromMinute = fromMinute
    }
}

public enum PayLineKind: String, Codable, Sendable {
    case ordinary, penalty, publicHoliday, overtime, minimumEngagement
}

public struct PayLine: Identifiable, Hashable, Sendable {
    public var label: String
    public var kind: PayLineKind
    public var minutes: Int
    public var percent: Decimal
    /// Dollar rate per hour for this line.
    public var rate: Decimal
    public var amount: Decimal
    public var id: String { "\(label)|\(percent)" }
    public var hours: Decimal { Decimal(minutes: minutes) }
}

public struct ShiftPay: Identifiable, Hashable, Sendable {
    public var id: UUID { shiftID }
    public var shiftID: UUID
    public var lines: [PayLine]
    public var workedMinutes: Int
    public var paidMinutes: Int
    public var gross: Decimal
}

public struct PayBreakdown: Hashable, Sendable {
    public var lines: [PayLine] = []
    public var shifts: [ShiftPay] = []
    public var workedMinutes = 0
    public var paidMinutes = 0
    public var weekdayMinutes = 0
    public var saturdayMinutes = 0
    public var sundayMinutes = 0
    public var publicHolidayMinutes = 0
    public var penaltyMinutes = 0
    public var overtimeMinutes = 0
    public var gross: Decimal = 0
    /// Gross for ordinary hours (everything except overtime) — the base for super.
    public var ordinaryTimeEarnings: Decimal = 0
    public var rulesApplied: [String] = []
    public var warnings: [String] = []

    public static let empty = PayBreakdown()

    public func pay(for shiftID: UUID) -> ShiftPay? { shifts.first { $0.shiftID == shiftID } }
}

/// Prices shifts minute by minute against a `PayRuleSet`.
public struct PayrollEngine: Sendable {
    public var ruleSet: PayRuleSet
    public var employmentType: EmploymentType
    public var baseRate: Decimal
    public var holidays: [HolidayInput]
    public var calendar: Calendar

    public init(ruleSet: PayRuleSet, employmentType: EmploymentType, baseRate: Decimal,
                holidays: [HolidayInput] = [], calendar: Calendar = .app) {
        self.ruleSet = ruleSet
        self.employmentType = employmentType
        self.baseRate = baseRate
        self.holidays = holidays
        self.calendar = calendar
    }

    private struct Minute {
        let shiftIndex: Int
        let time: Date
        let day: Date
        let weekday: Int
        var label: String
        var kind: PayLineKind
        var percent: Decimal
        var holiday: HolidayInput?
        var isOvertime = false
    }

    private struct LineKey: Hashable {
        let label: String
        let kind: PayLineKind
        let percent: Decimal
    }

    // MARK: Public API

    /// Prices one shift on its own (no weekly overtime context).
    public func calculate(shift: ShiftInput) -> PayBreakdown {
        calculate(shifts: [shift])
    }

    /// Prices a set of shifts that belong to the same pay week.
    public func calculate(shifts input: [ShiftInput]) -> PayBreakdown {
        let shifts = input.sorted { $0.start < $1.start }
        var result = PayBreakdown()
        var rules = OrderedSet()
        rules.add("\(ruleSet.name) · \(employmentType.label) · base \(AUD.string(baseRate))/hr")
        if employmentType.isCasual {
            rules.add("Casual loading \(Self.pct(ruleSet.casualLoadingPercent)) added to each rate (not compounded)")
        }

        let holidayMap = Dictionary(holidays.map { (calendar.startOfDay(for: $0.date), $0) },
                                    uniquingKeysWith: { first, _ in first })

        var minutes: [Minute] = []
        var ranges: [Range<Int>] = []

        for (index, shift) in shifts.enumerated() {
            let startIndex = minutes.count
            guard shift.end > shift.start else {
                result.warnings.append("A shift that ends before it starts was skipped.")
                ranges.append(startIndex..<startIndex)
                continue
            }
            if index > 0, shift.start < shifts[index - 1].end {
                result.warnings.append("Two shifts overlap. Overlapping time is counted twice.")
            }
            let total = Int(shift.end.timeIntervalSince(shift.start) / 60)
            let breakMinutes = max(0, min(shift.unpaidBreakMinutes, total))
            var breakStart = shift.breakStart
                ?? shift.start.addingTimeInterval(Double((total - breakMinutes) / 2) * 60)
            let latestBreakStart = shift.end.addingTimeInterval(-Double(breakMinutes) * 60)
            breakStart = min(max(breakStart, shift.start), latestBreakStart)
            let breakEnd = breakStart.addingTimeInterval(Double(breakMinutes) * 60)
            if breakMinutes > 0 {
                rules.add("Unpaid break of \(breakMinutes) min deducted")
            }

            var groupUse: [String: Int] = [:]
            for m in 0..<total {
                let t = shift.start.addingTimeInterval(Double(m) * 60)
                if breakMinutes > 0, t >= breakStart, t < breakEnd { continue }
                minutes.append(classify(t, shiftIndex: index, holidays: holidayMap, groupUse: &groupUse, rules: &rules))
            }
            ranges.append(startIndex..<minutes.count)
        }

        applyOvertime(&minutes, shifts: shifts, ranges: ranges, rules: &rules)

        // Per-shift lines and minimum engagement.
        var weekLines: [LineKey: Int] = [:]
        var weekOrder: [LineKey] = []
        func addWeek(_ key: LineKey, _ count: Int) {
            if weekLines[key] == nil { weekOrder.append(key) }
            weekLines[key, default: 0] += count
        }

        for (index, range) in ranges.enumerated() {
            var shiftLines: [LineKey: Int] = [:]
            var order: [LineKey] = []
            for i in range {
                let m = minutes[i]
                let key = LineKey(label: m.label, kind: m.kind, percent: m.percent)
                if shiftLines[key] == nil { order.append(key) }
                shiftLines[key, default: 0] += 1
                tally(m, into: &result)
            }
            var paid = range.count
            let minimum = Self.minutes(ruleSet.minimumEngagementHours(for: employmentType))
            if paid > 0, paid < minimum, let last = range.last.map({ minutes[$0] }) {
                let topUp = minimum - paid
                let key = LineKey(label: "Minimum engagement top-up", kind: .minimumEngagement, percent: last.percent)
                order.append(key)
                shiftLines[key] = topUp
                paid += topUp
                rules.add("Minimum engagement: shifts under \(Self.hours(minimum)) are paid as \(Self.hours(minimum))")
            }
            let lines = order.map { makeLine($0, minutes: shiftLines[$0] ?? 0) }
            for key in order { addWeek(key, shiftLines[key] ?? 0) }
            result.shifts.append(ShiftPay(shiftID: shifts[index].id, lines: lines,
                                          workedMinutes: range.count, paidMinutes: paid,
                                          gross: lines.reduce(0) { $0 + $1.amount }))
            result.workedMinutes += range.count
            result.paidMinutes += paid
        }

        result.lines = weekOrder.map { makeLine($0, minutes: weekLines[$0] ?? 0) }
        result.gross = result.lines.reduce(0) { $0 + $1.amount }
        result.ordinaryTimeEarnings = result.lines.filter { $0.kind != .overtime }.reduce(0) { $0 + $1.amount }
        result.rulesApplied = rules.items
        return result
    }

    // MARK: Internals

    private func classify(_ t: Date, shiftIndex: Int, holidays: [Date: HolidayInput],
                          groupUse: inout [String: Int], rules: inout OrderedSet) -> Minute {
        let day = calendar.startOfDay(for: t)
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: t)
        let weekday = parts.weekday ?? 2
        let minuteOfDay = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)

        if let holiday = holidays[day], minuteOfDay >= holiday.fromMinute {
            let pct = employmentType.isCasual ? ruleSet.publicHolidayCasualPercent : ruleSet.publicHolidayPermanentPercent
            let from = holiday.fromMinute > 0 ? " (from \(Self.clock(holiday.fromMinute)))" : ""
            rules.add("Public holiday – \(holiday.name)\(from): \(Self.pct(pct)) (\(AUD.string(rate(pct)))/hr)")
            return Minute(shiftIndex: shiftIndex, time: t, day: day, weekday: weekday,
                          label: "Public holiday – \(holiday.name)", kind: .publicHoliday,
                          percent: pct, holiday: holiday)
        }

        let ordinaryPct = employmentType.isCasual ? ruleSet.ordinaryCasualPercent : ruleSet.ordinaryPermanentPercent
        if let band = ruleSet.bands.filter({ $0.covers(weekday: weekday, minuteOfDay: minuteOfDay) })
            .max(by: { $0.priority < $1.priority }) {
            var escalated = false
            if let after = band.escalateAfterHours {
                let used = groupUse[band.group, default: 0]
                escalated = used >= Self.minutes(after)
                groupUse[band.group] = used + 1
            }
            let pct = band.percent(for: employmentType, escalated: escalated)
            let label = escalated ? "\(band.name), after \(Self.hours(Self.minutes(band.escalateAfterHours ?? 0)))" : band.name
            rules.add("\(label): \(Self.pct(pct)) (\(AUD.string(rate(pct)))/hr)")
            return Minute(shiftIndex: shiftIndex, time: t, day: day, weekday: weekday, label: label,
                          kind: pct == ordinaryPct ? .ordinary : .penalty, percent: pct, holiday: nil)
        }

        rules.add("Ordinary hours: \(Self.pct(ordinaryPct)) (\(AUD.string(rate(ordinaryPct)))/hr)")
        return Minute(shiftIndex: shiftIndex, time: t, day: day, weekday: weekday, label: "Ordinary hours",
                      kind: .ordinary, percent: ordinaryPct, holiday: nil)
    }

    private func applyOvertime(_ minutes: inout [Minute], shifts: [ShiftInput], ranges: [Range<Int>],
                               rules: inout OrderedSet) {
        let ot = ruleSet.overtime
        guard ot.enabled, !minutes.isEmpty else { return }

        if let daily = ot.dailyThresholdHours {
            let limit = Self.minutes(daily)
            var used: [Date: Int] = [:]
            for (index, range) in ranges.enumerated() {
                let day = calendar.startOfDay(for: shifts[index].start)
                for i in range {
                    if used[day, default: 0] >= limit { minutes[i].isOvertime = true }
                    used[day, default: 0] += 1
                }
            }
        }
        if let weekly = ot.weeklyThresholdHours {
            let limit = Self.minutes(weekly)
            var ordinary = 0
            for i in minutes.indices where !minutes[i].isOvertime {
                if ordinary >= limit { minutes[i].isOvertime = true } else { ordinary += 1 }
            }
        }

        let casual = employmentType.isCasual
        let firstTier = Self.minutes(ot.firstTierHours)
        var tierUse: [Date: Int] = [:]
        for i in minutes.indices where minutes[i].isOvertime {
            let m = minutes[i]
            let day = calendar.startOfDay(for: shifts[m.shiftIndex].start)
            let pct: Decimal
            let label: String
            if m.holiday != nil {
                pct = casual ? ot.publicHolidayCasual : ot.publicHolidayPermanent
                label = "Overtime – public holiday"
            } else if m.weekday == 1 {
                pct = casual ? ot.sundayCasual : ot.sundayPermanent
                label = "Overtime – Sunday"
            } else {
                let used = tierUse[day, default: 0]
                tierUse[day] = used + 1
                if used < firstTier {
                    pct = casual ? ot.monSatFirstCasual : ot.monSatFirstPermanent
                    label = "Overtime – first \(Self.hours(firstTier))"
                } else {
                    pct = casual ? ot.monSatAfterCasual : ot.monSatAfterPermanent
                    label = "Overtime – after \(Self.hours(firstTier))"
                }
            }
            minutes[i].label = label
            minutes[i].kind = .overtime
            minutes[i].percent = pct
            rules.add("\(label): \(Self.pct(pct)) (\(AUD.string(rate(pct)))/hr)")
        }
        if minutes.contains(where: { $0.isOvertime }) {
            var limits: [String] = []
            if let d = ot.dailyThresholdHours { limits.append("\(Self.hours(Self.minutes(d))) a day") }
            if let w = ot.weeklyThresholdHours { limits.append("\(Self.hours(Self.minutes(w))) a week") }
            rules.add("Overtime applies after " + limits.joined(separator: " or "))
        }
    }

    private func tally(_ m: Minute, into result: inout PayBreakdown) {
        if m.holiday != nil { result.publicHolidayMinutes += 1 }
        else if m.weekday == 7 { result.saturdayMinutes += 1 }
        else if m.weekday == 1 { result.sundayMinutes += 1 }
        else { result.weekdayMinutes += 1 }
        if m.kind == .penalty { result.penaltyMinutes += 1 }
        if m.kind == .overtime { result.overtimeMinutes += 1 }
    }

    private func makeLine(_ key: LineKey, minutes: Int) -> PayLine {
        let amount = (Decimal(minutes) * baseRate * key.percent / 6000).roundedTo(2)
        return PayLine(label: key.label, kind: key.kind, minutes: minutes, percent: key.percent,
                       rate: rate(key.percent), amount: amount)
    }

    public func rate(_ percent: Decimal) -> Decimal { (baseRate * percent / 100).roundedTo(4) }

    static func minutes(_ hours: Decimal) -> Int { (hours * 60).roundedTo(0).asInt }
    static func hours(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60) hrs" : HoursFormat.string(minutes: minutes)
    }
    static func pct(_ value: Decimal) -> String { "\(NSDecimalNumber(decimal: value).stringValue)%" }
    static func clock(_ minuteOfDay: Int) -> String {
        let h = minuteOfDay / 60, m = minuteOfDay % 60
        let suffix = h >= 12 ? "pm" : "am"
        let h12 = h % 12 == 0 ? 12 : h % 12
        return m == 0 ? "\(h12)\(suffix)" : String(format: "%d:%02d%@", h12, m, suffix)
    }
}

/// Keeps insertion order, drops duplicates. Used for the "rules applied" list.
struct OrderedSet {
    private(set) var items: [String] = []
    private var seen: Set<String> = []
    mutating func add(_ s: String) {
        if seen.insert(s).inserted { items.append(s) }
    }
}
