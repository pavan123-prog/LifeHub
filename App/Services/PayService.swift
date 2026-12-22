import Foundation

/// One employer's pay for one week (Monday to Sunday).
struct WeekPay: Identifiable {
    var employerID: UUID
    var employerName: String
    var weekStart: Date
    var breakdown: PayBreakdown
    var tax: Decimal
    var superAmount: Decimal
    var taxScale: TaxScale
    var shiftCount: Int
    var id: String { "\(employerID)-\(weekStart.timeIntervalSince1970)" }
    var gross: Decimal { breakdown.gross }
    var net: Decimal { gross - tax }
}

/// Totals across employers for a week.
struct WeekSummary {
    var weekStart: Date
    var pays: [WeekPay]
    var gross: Decimal { pays.reduce(0) { $0 + $1.gross } }
    var tax: Decimal { pays.reduce(0) { $0 + $1.tax } }
    var net: Decimal { gross - tax }
    var superAmount: Decimal { pays.reduce(0) { $0 + $1.superAmount } }
    var paidMinutes: Int { pays.reduce(0) { $0 + $1.breakdown.paidMinutes } }
    var weekdayMinutes: Int { pays.reduce(0) { $0 + $1.breakdown.weekdayMinutes } }
    var saturdayMinutes: Int { pays.reduce(0) { $0 + $1.breakdown.saturdayMinutes } }
    var sundayMinutes: Int { pays.reduce(0) { $0 + $1.breakdown.sundayMinutes } }
    var publicHolidayMinutes: Int { pays.reduce(0) { $0 + $1.breakdown.publicHolidayMinutes } }
    var overtimeMinutes: Int { pays.reduce(0) { $0 + $1.breakdown.overtimeMinutes } }
}

enum PayService {
    static func engine(for employer: Employer, holidays: [HolidayInput], calendar: Calendar = .app) -> PayrollEngine {
        PayrollEngine(ruleSet: employer.ruleSet, employmentType: employer.employmentType,
                      baseRate: employer.baseRate, holidays: holidays, calendar: calendar)
    }

    /// Prices a set of shifts for an employer: by the pay rules, or from the amounts you entered.
    static func breakdown(employer: Employer, shifts: [Shift], holidays: [HolidayInput], calendar: Calendar = .app) -> PayBreakdown {
        if employer.entersEarnings {
            return manualBreakdown(shifts.map { ManualShift(id: $0.id, start: $0.payStart, end: $0.payEnd,
                                                            breakMinutes: $0.unpaidBreakMinutes, earnings: $0.manualEarnings) },
                                   scale: employer.taxScale, calendar: calendar)
        }
        return engine(for: employer, holidays: holidays, calendar: calendar).calculate(shifts: shifts.map(\.input))
    }

    struct ManualShift {
        var id: UUID, start: Date, end: Date, breakMinutes: Int, earnings: Decimal
    }

    /// Shifts where you typed in what you earned. Hours are tracked for history, money is exactly what you entered.
    static func manualBreakdown(_ items: [ManualShift], scale: TaxScale, calendar: Calendar = .app) -> PayBreakdown {
        var b = PayBreakdown()
        var totalMinutes = 0
        for item in items.sorted(by: { $0.start < $1.start }) {
            let minutes = max(0, Int(item.end.timeIntervalSince(item.start) / 60) - item.breakMinutes)
            let line = PayLine(label: "Earnings entered", kind: .ordinary, minutes: minutes, percent: 0, rate: 0, amount: item.earnings)
            b.shifts.append(ShiftPay(shiftID: item.id, lines: [line], workedMinutes: minutes, paidMinutes: minutes, gross: item.earnings))
            switch calendar.component(.weekday, from: item.start) {
            case 7: b.saturdayMinutes += minutes
            case 1: b.sundayMinutes += minutes
            default: b.weekdayMinutes += minutes
            }
            totalMinutes += minutes
            b.gross += item.earnings
        }
        b.workedMinutes = totalMinutes
        b.paidMinutes = totalMinutes
        b.lines = items.isEmpty ? [] : [PayLine(label: "Earnings entered", kind: .ordinary, minutes: totalMinutes, percent: 0, rate: 0, amount: b.gross)]
        b.ordinaryTimeEarnings = 0 // no super on contractor income
        b.rulesApplied = ["You enter what you earned for each shift (Uber, gig or cash work)",
                          scale == .noWithholding ? "No tax withheld. As a contractor, set some aside for your tax return" : "Tax estimated with ATO \(scale.shortLabel)"]
        return b
    }

    static func weekRange(_ date: Date, calendar: Calendar = .app) -> Range<Date> {
        let s = calendar.startOfWeek(for: date)
        return s..<calendar.date(byAdding: .day, value: 7, to: s)!
    }

    static func payableShifts(_ shifts: [Shift], employer: Employer, in range: Range<Date>) -> [Shift] {
        shifts.filter { $0.employer?.id == employer.id && $0.status != .cancelled && range.contains($0.payStart) }
    }

    static func weekPay(employer: Employer, shifts: [Shift], weekContaining date: Date,
                        holidays: [HolidayInput], calendar: Calendar = .app) -> WeekPay {
        let range = weekRange(date, calendar: calendar)
        let week = payableShifts(shifts, employer: employer, in: range)
        let priced = breakdown(employer: employer, shifts: week, holidays: holidays, calendar: calendar)
        // Tax is estimated per week. A fortnightly pay is taxed as two weeks, so the per-week figure is the same.
        let tax = TaxEstimator.weekly(gross: priced.gross, scale: employer.taxScale)
        let sup = employer.entersEarnings ? 0 : TaxEstimator.superGuarantee(ordinaryTimeEarnings: priced.ordinaryTimeEarnings, rate: employer.superRate)
        return WeekPay(employerID: employer.id, employerName: employer.name, weekStart: range.lowerBound,
                       breakdown: priced, tax: tax, superAmount: sup, taxScale: employer.taxScale,
                       shiftCount: week.count)
    }

    static func weekSummary(employers: [Employer], shifts: [Shift], weekContaining date: Date,
                            holidays: [HolidayInput], calendar: Calendar = .app) -> WeekSummary {
        let pays = employers.map { weekPay(employer: $0, shifts: shifts, weekContaining: date, holidays: holidays, calendar: calendar) }
            .filter { $0.shiftCount > 0 }
        return WeekSummary(weekStart: weekRange(date, calendar: calendar).lowerBound, pays: pays)
    }

    /// Estimated pay for every week overlapping [from, to), summed. Used for payslip comparison and forecasts.
    static func estimate(employer: Employer, shifts: [Shift], from: Date, to: Date, holidays: [HolidayInput],
                         onlyScheduled: Bool = false, calendar: Calendar = .app) -> (gross: Decimal, tax: Decimal, minutes: Int) {
        var gross: Decimal = 0, tax: Decimal = 0, minutes = 0
        var cursor = calendar.startOfWeek(for: from)
        while cursor < to {
            let next = calendar.date(byAdding: .day, value: 7, to: cursor)!
            let weekShifts = payableShifts(shifts, employer: employer, in: cursor..<next)
            // Price the whole week (for overtime context), then keep only the shifts inside [from, to).
            let b = breakdown(employer: employer, shifts: weekShifts, holidays: holidays, calendar: calendar)
            let inRange = weekShifts.filter { $0.payStart >= from && $0.payStart < to && (!onlyScheduled || $0.status == .scheduled) }
            let g = inRange.compactMap { b.pay(for: $0.id)?.gross }.reduce(0, +)
            let m = inRange.compactMap { b.pay(for: $0.id)?.paidMinutes }.reduce(0, +)
            gross += g
            minutes += m
            if b.gross > 0 {
                let weekTax = TaxEstimator.weekly(gross: b.gross, scale: employer.taxScale)
                tax += (weekTax * g / b.gross).roundedTo(2)
            }
            cursor = next
        }
        return (gross, tax, minutes)
    }

    /// Quick quote for a shift you haven't accepted yet, in the context of the week's other shifts.
    static func quote(start: Date, end: Date, breakMinutes: Int, employer: Employer, existing: [Shift],
                      holidays: [HolidayInput], earnings: Decimal = 0, calendar: Calendar = .app) -> ShiftQuote {
        let range = weekRange(start, calendar: calendar)
        let weekShifts = payableShifts(existing, employer: employer, in: range)
        let candidateID = UUID()
        let before: PayBreakdown
        let after: PayBreakdown
        if employer.entersEarnings {
            let items = weekShifts.map { ManualShift(id: $0.id, start: $0.payStart, end: $0.payEnd, breakMinutes: $0.unpaidBreakMinutes, earnings: $0.manualEarnings) }
            before = manualBreakdown(items, scale: employer.taxScale, calendar: calendar)
            after = manualBreakdown(items + [ManualShift(id: candidateID, start: start, end: end, breakMinutes: breakMinutes, earnings: earnings)],
                                    scale: employer.taxScale, calendar: calendar)
        } else {
            let eng = engine(for: employer, holidays: holidays, calendar: calendar)
            let week = weekShifts.map(\.input)
            before = eng.calculate(shifts: week)
            after = eng.calculate(shifts: week + [ShiftInput(id: candidateID, start: start, end: end, unpaidBreakMinutes: breakMinutes)])
        }
        let taxBefore = TaxEstimator.weekly(gross: before.gross, scale: employer.taxScale)
        let taxAfter = TaxEstimator.weekly(gross: after.gross, scale: employer.taxScale)
        return ShiftQuote(shift: after.pay(for: candidateID), week: after,
                          extraGross: after.gross - before.gross, extraTax: taxAfter - taxBefore)
    }
}

struct ShiftQuote {
    /// This shift's own lines (rates as priced within the week).
    var shift: ShiftPay?
    /// The whole week including this shift.
    var week: PayBreakdown
    /// How much the week's gross goes up by taking the shift.
    var extraGross: Decimal
    var extraTax: Decimal
    var extraNet: Decimal { extraGross - extraTax }
}
