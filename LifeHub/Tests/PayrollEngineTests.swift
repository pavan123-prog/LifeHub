import XCTest
@testable import LifeHub

final class PayrollEngineTests: XCTestCase {
    let cal = Calendar.adelaide()
    let base = Decimal(string: "28.26")!

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func engine(_ type: EmploymentType = .casual, rules: PayRuleSet = PayRulePresets.woolworthsEA2024) -> PayrollEngine {
        PayrollEngine(ruleSet: rules, employmentType: type, baseRate: base,
                      holidays: PublicHolidaySeed.inputs(calendar: cal), calendar: cal)
    }

    func money(_ s: String) -> Decimal { Decimal(string: s)! }

    // Mon 21 Dec 2026, 9:00–17:00 with a 30 min break: 7.5 hrs at 125%.
    func testWeekdayCasualWithBreak() {
        let r = engine().calculate(shift: ShiftInput(start: date(2026, 12, 21, 9), end: date(2026, 12, 21, 17), unpaidBreakMinutes: 30))
        XCTAssertEqual(r.workedMinutes, 450)
        XCTAssertEqual(r.gross, money("264.94"))
        XCTAssertEqual(r.weekdayMinutes, 450)
        XCTAssertTrue(r.rulesApplied.contains { $0.contains("Unpaid break of 30 min") })
    }

    // Sat 2 Jan 2027, 16:00–23:30: 7 hrs Saturday 150% + 30 min night 175%.
    func testSaturdayIntoNight() {
        let r = engine().calculate(shift: ShiftInput(start: date(2027, 1, 2, 16), end: date(2027, 1, 2, 23, 30)))
        XCTAssertEqual(r.lines.count, 2)
        XCTAssertEqual(r.gross, money("321.46"))
        XCTAssertEqual(r.saturdayMinutes, 450)
        XCTAssertEqual(r.penaltyMinutes, 450)
    }

    // Sun 3 Jan 2027, 8:00–12:00: 1 hr before 9am at 225% + 3 hrs at 175%.
    func testSundayEarly() {
        let r = engine().calculate(shift: ShiftInput(start: date(2027, 1, 3, 8), end: date(2027, 1, 3, 12)))
        XCTAssertEqual(r.gross, money("211.96"))
        XCTAssertEqual(r.sundayMinutes, 240)
    }

    // Christmas Eve 2026 (Thu) 15:00–21:00: public holiday only from 7pm in SA.
    func testChristmasEvePartDay() {
        let r = engine().calculate(shift: ShiftInput(start: date(2026, 12, 24, 15), end: date(2026, 12, 24, 21)))
        XCTAssertEqual(r.publicHolidayMinutes, 120)
        XCTAssertEqual(r.gross, money("289.67"))
        let ph = r.lines.first { $0.kind == .publicHoliday }
        XCTAssertEqual(ph?.percent, 250)
        XCTAssertEqual(ph?.amount, money("141.30"))
    }

    // Fri 8 Jan 2027 22:00 – Sat 03:30: night rate escalates after 3 hrs.
    func testNightEscalation() {
        let r = engine().calculate(shift: ShiftInput(start: date(2027, 1, 8, 22), end: date(2027, 1, 9, 3, 30)))
        XCTAssertEqual(r.gross, money("286.14"))
        let escalated = r.lines.first { $0.percent == 225 }
        XCTAssertEqual(escalated?.minutes, 90)
    }

    // Tue 12 Jan 2027, 10:00–12:00: topped up to the 3 hr minimum.
    func testMinimumEngagement() {
        let r = engine().calculate(shift: ShiftInput(start: date(2027, 1, 12, 10), end: date(2027, 1, 12, 12)))
        XCTAssertEqual(r.workedMinutes, 120)
        XCTAssertEqual(r.paidMinutes, 180)
        XCTAssertEqual(r.gross, money("105.98"))
        XCTAssertTrue(r.lines.contains { $0.kind == .minimumEngagement && $0.minutes == 60 })
    }

    // Wed 13 Jan 2027, 7:00–18:30, 30 min break: 11 paid hrs, last 2 are overtime.
    func testDailyOvertime() {
        let r = engine().calculate(shift: ShiftInput(start: date(2027, 1, 13, 7), end: date(2027, 1, 13, 18, 30), unpaidBreakMinutes: 30))
        XCTAssertEqual(r.overtimeMinutes, 120)
        XCTAssertEqual(r.gross, money("416.84"))
        XCTAssertEqual(r.ordinaryTimeEarnings, money("317.93"))
    }

    // Five 8 hr weekday shifts = 40 hrs: 2 hrs over the 38 hr week.
    func testWeeklyOvertime() {
        let shifts = (18...22).map { d in ShiftInput(start: date(2027, 1, d, 9), end: date(2027, 1, d, 17)) }
        let r = engine().calculate(shifts: shifts)
        XCTAssertEqual(r.overtimeMinutes, 120)
        XCTAssertEqual(r.gross, money("1441.26"))
        XCTAssertEqual(r.shifts.count, 5)
    }

    func testPartTimeSaturday() {
        let r = engine(.partTime).calculate(shift: ShiftInput(start: date(2027, 1, 16, 9), end: date(2027, 1, 16, 13)))
        XCTAssertEqual(r.gross, money("141.30"))
    }

    func testFlatRate() {
        let r = PayrollEngine(ruleSet: PayRulePresets.flatRate, employmentType: .casual, baseRate: 30, calendar: cal)
            .calculate(shift: ShiftInput(start: date(2027, 1, 17, 10), end: date(2027, 1, 17, 12)))
        XCTAssertEqual(r.gross, 60)
    }

    func testInvalidShiftIsSkipped() {
        let r = engine().calculate(shift: ShiftInput(start: date(2027, 1, 12, 12), end: date(2027, 1, 12, 10)))
        XCTAssertEqual(r.gross, 0)
        XCTAssertFalse(r.warnings.isEmpty)
    }
}

final class TaxEstimatorTests: XCTestCase {
    func testScale2() {
        XCTAssertEqual(TaxEstimator.weekly(gross: 300, scale: .taxFreeThreshold), 0)
        XCTAssertEqual(TaxEstimator.weekly(gross: 400, scale: .taxFreeThreshold), 6)
        XCTAssertEqual(TaxEstimator.weekly(gross: 600, scale: .taxFreeThreshold), 42)
    }

    func testScale1() {
        XCTAssertEqual(TaxEstimator.weekly(gross: 600, scale: .noTaxFreeThreshold), 120)
    }

    func testFortnightly() {
        XCTAssertEqual(TaxEstimator.perPay(gross: 1200, scale: .taxFreeThreshold, cycle: .fortnightly), 84)
    }

    func testNoTFN() {
        XCTAssertEqual(TaxEstimator.weekly(gross: Decimal(string: "600.80")!, scale: .noTFN), 282)
    }

    func testSuper() {
        XCTAssertEqual(TaxEstimator.superGuarantee(ordinaryTimeEarnings: 1000), 120)
    }
}
