import Foundation

// MARK: - Employment basics

public enum EmploymentType: String, Codable, CaseIterable, Identifiable, Sendable {
    case casual, partTime, fullTime
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .casual: return "Casual"
        case .partTime: return "Part-time"
        case .fullTime: return "Full-time"
        }
    }
    public var isCasual: Bool { self == .casual }
}

/// A time-of-week band that attracts a rate. Percent values are percentages of the BASE rate
/// (casual percentages already include the casual loading, added not compounded).
public struct PenaltyBand: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    /// Bands that share a group share their "first N hours" counter (e.g. two halves of the overnight band).
    public var group: String
    /// Calendar weekdays: 1 = Sunday ... 7 = Saturday.
    public var weekdays: Set<Int>
    /// Minutes after local midnight, start inclusive.
    public var startMinute: Int
    /// Minutes after local midnight, end exclusive (max 1440).
    public var endMinute: Int
    public var permanentPercent: Decimal
    public var casualPercent: Decimal
    /// After this many hours inside the group (per shift) the escalated rate applies.
    public var escalateAfterHours: Decimal?
    public var escalatedPermanentPercent: Decimal?
    public var escalatedCasualPercent: Decimal?
    /// Higher wins when two bands cover the same minute.
    public var priority: Int

    public init(name: String, group: String? = nil, weekdays: Set<Int>, start: Int, end: Int,
                permanent: Decimal, casual: Decimal, escalateAfterHours: Decimal? = nil,
                escalatedPermanent: Decimal? = nil, escalatedCasual: Decimal? = nil, priority: Int = 1) {
        self.name = name
        self.group = group ?? name
        self.weekdays = weekdays
        self.startMinute = start
        self.endMinute = end
        self.permanentPercent = permanent
        self.casualPercent = casual
        self.escalateAfterHours = escalateAfterHours
        self.escalatedPermanentPercent = escalatedPermanent
        self.escalatedCasualPercent = escalatedCasual
        self.priority = priority
    }

    public func covers(weekday: Int, minuteOfDay: Int) -> Bool {
        weekdays.contains(weekday) && minuteOfDay >= startMinute && minuteOfDay < endMinute
    }

    public func percent(for type: EmploymentType, escalated: Bool) -> Decimal {
        if escalated {
            if type.isCasual, let e = escalatedCasualPercent { return e }
            if !type.isCasual, let e = escalatedPermanentPercent { return e }
        }
        return type.isCasual ? casualPercent : permanentPercent
    }
}

public struct OvertimeRule: Codable, Hashable, Sendable {
    public var enabled: Bool = true
    /// Paid hours in one day beyond which overtime applies (nil = no daily limit).
    public var dailyThresholdHours: Decimal? = 9
    /// Paid hours in one week beyond which overtime applies (nil = no weekly limit).
    public var weeklyThresholdHours: Decimal? = 38
    public var firstTierHours: Decimal = 3
    public var monSatFirstPermanent: Decimal = 150
    public var monSatFirstCasual: Decimal = 175
    public var monSatAfterPermanent: Decimal = 200
    public var monSatAfterCasual: Decimal = 225
    public var sundayPermanent: Decimal = 200
    public var sundayCasual: Decimal = 225
    public var publicHolidayPermanent: Decimal = 250
    public var publicHolidayCasual: Decimal = 275

    public init() {}
}

/// A full, editable set of pay rules for one employer (an award or enterprise agreement).
public struct PayRuleSet: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var instrument: String
    public var bands: [PenaltyBand]
    /// Used for any minute that no band covers.
    public var ordinaryPermanentPercent: Decimal = 100
    public var ordinaryCasualPercent: Decimal = 125
    public var publicHolidayPermanentPercent: Decimal
    public var publicHolidayCasualPercent: Decimal
    public var overtime: OvertimeRule
    public var minimumEngagementCasualHours: Decimal
    public var minimumEngagementPartTimeHours: Decimal
    public var casualLoadingPercent: Decimal = 25
    public var notes: String = ""

    public init(name: String, instrument: String, bands: [PenaltyBand],
                publicHolidayPermanentPercent: Decimal, publicHolidayCasualPercent: Decimal,
                overtime: OvertimeRule = OvertimeRule(),
                minimumEngagementCasualHours: Decimal = 3, minimumEngagementPartTimeHours: Decimal = 3,
                notes: String = "") {
        self.name = name
        self.instrument = instrument
        self.bands = bands
        self.publicHolidayPermanentPercent = publicHolidayPermanentPercent
        self.publicHolidayCasualPercent = publicHolidayCasualPercent
        self.overtime = overtime
        self.minimumEngagementCasualHours = minimumEngagementCasualHours
        self.minimumEngagementPartTimeHours = minimumEngagementPartTimeHours
        self.notes = notes
    }

    public func minimumEngagementHours(for type: EmploymentType) -> Decimal {
        switch type {
        case .casual: return minimumEngagementCasualHours
        case .partTime: return minimumEngagementPartTimeHours
        case .fullTime: return 0
        }
    }
}

// MARK: - Presets

public enum PayRulePresets {
    static let monFri: Set<Int> = [2, 3, 4, 5, 6]
    static let monSat: Set<Int> = [2, 3, 4, 5, 6, 7]

    /// Woolworths Australian Food Group Agreement 2024, store team penalty table.
    /// Rates sourced from an independent summary of the agreement (verified against FWC copy by that site, Sep 2026).
    /// Check against your payslip and edit in Settings if anything differs.
    public static var woolworthsEA2024: PayRuleSet {
        var ot = OvertimeRule()
        ot.dailyThresholdHours = 9
        ot.weeklyThresholdHours = 38
        return PayRuleSet(
            name: "Woolworths EA 2024",
            instrument: "Woolworths Australian Food Group Agreement 2024 (AE525523)",
            bands: [
                PenaltyBand(name: "Weekday ordinary", weekdays: monFri, start: 7 * 60, end: 18 * 60,
                            permanent: 100, casual: 125, priority: 1),
                PenaltyBand(name: "Weekday evening (6pm–11pm)", weekdays: monFri, start: 18 * 60, end: 23 * 60,
                            permanent: 125, casual: 150, priority: 2),
                PenaltyBand(name: "Saturday", weekdays: [7], start: 7 * 60, end: 23 * 60,
                            permanent: 125, casual: 150, priority: 2),
                PenaltyBand(name: "Night (11pm–7am)", group: "night", weekdays: monSat, start: 0, end: 7 * 60,
                            permanent: 150, casual: 175, escalateAfterHours: 3,
                            escalatedPermanent: 200, escalatedCasual: 225, priority: 3),
                PenaltyBand(name: "Night (11pm–7am)", group: "night", weekdays: monSat, start: 23 * 60, end: 24 * 60,
                            permanent: 150, casual: 175, escalateAfterHours: 3,
                            escalatedPermanent: 200, escalatedCasual: 225, priority: 3),
                PenaltyBand(name: "Sunday (9am–11pm)", weekdays: [1], start: 9 * 60, end: 23 * 60,
                            permanent: 150, casual: 175, priority: 2),
                PenaltyBand(name: "Sunday early/late", group: "sunday-outer", weekdays: [1], start: 0, end: 9 * 60,
                            permanent: 200, casual: 225, priority: 3),
                PenaltyBand(name: "Sunday early/late", group: "sunday-outer", weekdays: [1], start: 23 * 60, end: 24 * 60,
                            permanent: 200, casual: 225, priority: 3),
            ],
            publicHolidayPermanentPercent: 225,
            publicHolidayCasualPercent: 250,
            overtime: ot,
            minimumEngagementCasualHours: 3,
            minimumEngagementPartTimeHours: 3,
            notes: "Casual loading (25%) is added to penalties, not multiplied. Verify minimum engagement and overtime limits in the agreement."
        )
    }

    /// General Retail Industry Award 2020 [MA000004].
    public static var generalRetailAward: PayRuleSet {
        var ot = OvertimeRule()
        ot.dailyThresholdHours = 9
        ot.weeklyThresholdHours = 38
        return PayRuleSet(
            name: "General Retail Award",
            instrument: "General Retail Industry Award 2020 [MA000004]",
            bands: [
                PenaltyBand(name: "Weekday ordinary", weekdays: monFri, start: 7 * 60, end: 18 * 60,
                            permanent: 100, casual: 125, priority: 1),
                PenaltyBand(name: "Weekday after 6pm", weekdays: monFri, start: 18 * 60, end: 24 * 60,
                            permanent: 125, casual: 150, priority: 2),
                PenaltyBand(name: "Saturday", weekdays: [7], start: 0, end: 24 * 60,
                            permanent: 125, casual: 150, priority: 2),
                PenaltyBand(name: "Sunday", weekdays: [1], start: 0, end: 24 * 60,
                            permanent: 150, casual: 175, priority: 2),
            ],
            publicHolidayPermanentPercent: 225,
            publicHolidayCasualPercent: 250,
            overtime: ot,
            minimumEngagementCasualHours: 3,
            minimumEngagementPartTimeHours: 3,
            notes: "Award minimums. Your employer can pay more. Early-morning (before 7am) penalties are not preset: add a band in Settings if your award level has one. Confirm against the Fair Work pay guide."
        )
    }

    /// Flat hourly rate, no penalties (labour hire, gig work, etc.).
    public static var flatRate: PayRuleSet {
        var ot = OvertimeRule()
        ot.enabled = false
        return PayRuleSet(
            name: "Flat rate",
            instrument: "No penalties",
            bands: [],
            publicHolidayPermanentPercent: 100,
            publicHolidayCasualPercent: 100,
            overtime: ot,
            minimumEngagementCasualHours: 0,
            minimumEngagementPartTimeHours: 0
        ).withOrdinary(permanent: 100, casual: 100)
    }

    public static var all: [PayRuleSet] { [woolworthsEA2024, generalRetailAward, flatRate] }
}

extension PayRuleSet {
    func withOrdinary(permanent: Decimal, casual: Decimal) -> PayRuleSet {
        var copy = self
        copy.ordinaryPermanentPercent = permanent
        copy.ordinaryCasualPercent = casual
        return copy
    }
}
