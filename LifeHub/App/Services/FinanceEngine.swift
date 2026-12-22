import Foundation

struct CategoryAmount: Identifiable, Hashable {
    var category: MoneyCategory
    var amount: Decimal
    var id: String { category.rawValue }
}

struct PeriodAmount: Identifiable, Hashable {
    var start: Date
    var label: String
    var income: Decimal
    var expenses: Decimal
    var id: Date { start }
}

struct UpcomingBill: Identifiable, Hashable {
    var name: String
    var date: Date
    var amount: Decimal
    var category: MoneyCategory
    var recurringID: UUID
    var id: String { "\(recurringID)-\(date.timeIntervalSince1970)" }
}

struct BudgetStatus: Identifiable {
    var budget: Budget
    var spent: Decimal
    var periodStart: Date
    var id: UUID { budget.id }
    var remaining: Decimal { budget.limit - spent }
    var fraction: Double { budget.limit > 0 ? (spent / budget.limit).asDouble : 0 }
    var isOver: Bool { spent > budget.limit }
    var isNearLimit: Bool { fraction * 100 >= Double(budget.alertPercent) }
}

struct Insight: Identifiable, Hashable {
    enum Tone { case neutral, good, warning }
    var symbol: String
    var title: String
    var detail: String
    var tone: Tone
    var id: String { title }
}

enum FinancialYear {
    /// Australian financial year starts 1 July.
    static func start(for date: Date, calendar: Calendar = .app) -> Date {
        let c = calendar.dateComponents([.year, .month], from: date)
        let year = (c.month ?? 1) >= 7 ? (c.year ?? 2026) : (c.year ?? 2026) - 1
        return calendar.date(from: DateComponents(year: year, month: 7, day: 1))!
    }

    static func label(for date: Date, calendar: Calendar = .app) -> String {
        let y = calendar.component(.year, from: start(for: date, calendar: calendar))
        return "FY \(y)–\(String(y + 1).suffix(2))"
    }
}

/// All money figures for the dashboard and the Money tab, computed in one pass.
struct FinanceSnapshot {
    var balance: Decimal = 0
    var everydayBalance: Decimal = 0
    var savingsBalance: Decimal = 0
    var monthIncome: Decimal = 0
    var monthExpenses: Decimal = 0
    var categoryBreakdown: [CategoryAmount] = []
    var weeklySpending: [PeriodAmount] = []
    var monthlyHistory: [PeriodAmount] = []
    var upcomingBills: [UpcomingBill] = []
    var billsDueThisMonth: Decimal = 0
    var recurringIncomeThisMonth: Decimal = 0
    var expectedShiftNetThisMonth: Decimal = 0
    var expectedShiftNetThisWeek: Decimal = 0
    var averageDailySpend: Decimal = 0
    var projectedMonthEnd: Decimal = 0
    var safeToSpend: Decimal = 0
    var safeToSpendPerDay: Decimal = 0
    var daysLeftInMonth: Int = 0
    var budgets: [BudgetStatus] = []
    var insights: [Insight] = []
    var fyIncome: Decimal = 0
    var fyLabel: String = ""
    var emergencyTarget: Decimal = 0

    init() {}

    init(accounts: [Account], transactions: [MoneyTransaction], recurring: [RecurringItem], budgets: [Budget],
         goals: [SavingsGoal], employers: [Employer], shifts: [Shift], holidays: [HolidayInput],
         now: Date = .now, calendar: Calendar = .app) {
        let cal = calendar
        let monthStart = cal.dateInterval(of: .month, for: now)!.start
        let monthEnd = cal.dateInterval(of: .month, for: now)!.end
        let today = cal.startOfDay(for: now)
        daysLeftInMonth = max(1, cal.dateComponents([.day], from: today, to: monthEnd).day ?? 1)

        // Balances
        balance = accounts.filter { $0.type != .credit }.reduce(0) { $0 + $1.balance }
            + accounts.filter { $0.type == .credit }.reduce(0) { $0 + $1.balance }
        everydayBalance = accounts.filter { $0.type == .everyday }.reduce(0) { $0 + $1.balance }
        savingsBalance = accounts.filter { $0.type == .savings || $0.type == .emergency }.reduce(0) { $0 + $1.balance }

        // This month
        let monthTx = transactions.filter { $0.date >= monthStart && $0.date < monthEnd }
        monthIncome = monthTx.filter { $0.direction == .income }.reduce(0) { $0 + $1.amount }
        monthExpenses = monthTx.filter { $0.direction == .expense }.reduce(0) { $0 + $1.amount }
        var byCat: [MoneyCategory: Decimal] = [:]
        for t in monthTx where t.direction == .expense { byCat[t.category, default: 0] += t.amount }
        categoryBreakdown = byCat.map { CategoryAmount(category: $0.key, amount: $0.value) }.sorted { $0.amount > $1.amount }

        // Weekly spending, last 8 weeks
        let thisWeek = cal.startOfWeek(for: now)
        let weekFormatter = DateFormatter()
        weekFormatter.dateFormat = "d MMM"
        weeklySpending = (0..<8).reversed().map { back in
            let s = cal.date(byAdding: .day, value: -7 * back, to: thisWeek)!
            let e = cal.date(byAdding: .day, value: 7, to: s)!
            let w = transactions.filter { $0.date >= s && $0.date < e }
            return PeriodAmount(start: s, label: weekFormatter.string(from: s),
                                income: w.filter { $0.direction == .income }.reduce(0) { $0 + $1.amount },
                                expenses: w.filter { $0.direction == .expense }.reduce(0) { $0 + $1.amount })
        }

        // Monthly history, last 6 months
        let monthFormatter = DateFormatter()
        monthFormatter.dateFormat = "MMM"
        monthlyHistory = (0..<6).reversed().map { back in
            let s = cal.date(byAdding: .month, value: -back, to: monthStart)!
            let e = cal.date(byAdding: .month, value: 1, to: s)!
            let m = transactions.filter { $0.date >= s && $0.date < e }
            return PeriodAmount(start: s, label: monthFormatter.string(from: s),
                                income: m.filter { $0.direction == .income }.reduce(0) { $0 + $1.amount },
                                expenses: m.filter { $0.direction == .expense }.reduce(0) { $0 + $1.amount })
        }

        // Bills and recurring income
        let horizon = cal.date(byAdding: .day, value: 30, to: today)!
        for r in recurring where r.active {
            for d in r.occurrences(from: today, to: max(horizon, monthEnd), calendar: cal) {
                if r.direction == .expense {
                    if d < horizon {
                        upcomingBills.append(UpcomingBill(name: r.name, date: d, amount: r.amount, category: r.category, recurringID: r.id))
                    }
                    if d < monthEnd { billsDueThisMonth += r.amount }
                } else if r.direction == .income, d < monthEnd {
                    recurringIncomeThisMonth += r.amount
                }
            }
        }
        upcomingBills.sort { $0.date < $1.date }

        // Expected pay from shifts still to come this month / this week
        for e in employers {
            expectedShiftNetThisMonth += Self.net(PayService.estimate(employer: e, shifts: shifts, from: now, to: monthEnd,
                                                                    holidays: holidays, onlyScheduled: true, calendar: cal))
            let weekEnd = cal.date(byAdding: .day, value: 7, to: thisWeek)!
            expectedShiftNetThisWeek += Self.net(PayService.estimate(employer: e, shifts: shifts, from: thisWeek, to: weekEnd,
                                                                   holidays: holidays, calendar: cal))
        }

        // Everyday spending pace: last 28 days, not counting recurring bills (they're forecast separately)
        let since = cal.date(byAdding: .day, value: -28, to: today)!
        let discretionary = transactions.filter { $0.direction == .expense && $0.date >= since && $0.recurringID == nil }
            .reduce(Decimal(0)) { $0 + $1.amount }
        averageDailySpend = (discretionary / 28).roundedTo(2)

        let available = everydayBalance + expectedShiftNetThisMonth + recurringIncomeThisMonth - billsDueThisMonth
        projectedMonthEnd = (available - averageDailySpend * Decimal(daysLeftInMonth)).roundedTo(2)
        safeToSpend = max(0, available).roundedTo(2)
        safeToSpendPerDay = (safeToSpend / Decimal(daysLeftInMonth)).roundedTo(2)

        // Budgets
        self.budgets = budgets.map { b in
            let start = b.period == .weekly ? thisWeek : monthStart
            let spent = transactions.filter { $0.direction == .expense && $0.category == b.category && $0.date >= start && $0.date <= now }
                .reduce(Decimal(0)) { $0 + $1.amount }
            return BudgetStatus(budget: b, spent: spent, periodStart: start)
        }.sorted { $0.fraction > $1.fraction }

        // Financial year
        let fyStart = FinancialYear.start(for: now, calendar: cal)
        fyIncome = transactions.filter { $0.direction == .income && $0.date >= fyStart }.reduce(0) { $0 + $1.amount }
        fyLabel = FinancialYear.label(for: now, calendar: cal)

        // Emergency fund target: 3 months of essential spending (recurring essentials + average essentials)
        let essentialsMonthly = recurring.filter { $0.active && $0.direction == .expense && $0.category.isEssential }
            .reduce(Decimal(0)) { $0 + $1.amount * $1.frequency.perMonthFactor }
        emergencyTarget = (max(essentialsMonthly, monthExpenses) * 3).roundedTo(0)

        insights = Self.makeInsights(self, transactions: transactions, recurring: recurring, employers: employers,
                                     shifts: shifts, holidays: holidays, now: now, calendar: cal)
    }

    private static func net(_ e: (gross: Decimal, tax: Decimal, minutes: Int)) -> Decimal { e.gross - e.tax }

    private static func makeInsights(_ s: FinanceSnapshot, transactions: [MoneyTransaction], recurring: [RecurringItem],
                                     employers: [Employer], shifts: [Shift], holidays: [HolidayInput],
                                     now: Date, calendar cal: Calendar) -> [Insight] {
        var out: [Insight] = []
        let weeks = s.weeklySpending.dropLast() // completed weeks only
        let recentWeeks = weeks.suffix(4)
        if !recentWeeks.isEmpty {
            let avg = (recentWeeks.reduce(Decimal(0)) { $0 + $1.expenses } / Decimal(recentWeeks.count)).roundedTo(2)
            out.append(Insight(symbol: "chart.bar.fill", title: "You spend about \(AUD.short(avg)) a week",
                               detail: "Average of the last \(recentWeeks.count) full weeks.", tone: .neutral))
        }

        // Rent per month: recurring rent if set up, otherwise this month's rent transactions.
        let recurringRent = recurring.filter { $0.active && $0.category == .rent && $0.direction == .expense }
            .reduce(Decimal(0)) { $0 + $1.amount * $1.frequency.perMonthFactor }.roundedTo(2)
        let rentThisMonth = s.categoryBreakdown.first { $0.category == .rent }?.amount ?? 0
        let monthlyRent = recurringRent > 0 ? recurringRent : rentThisMonth
        if monthlyRent > 0 {
            out.append(Insight(symbol: "house.fill", title: "Rent costs \(AUD.short(monthlyRent)) a month",
                               detail: recurringRent > 0 ? "From your recurring rent payment." : "From rent paid this month.",
                               tone: .neutral))
            if let hourly = netHourlyRate(employers: employers, shifts: shifts, holidays: holidays, now: now, calendar: cal), hourly > 0 {
                let hours = (monthlyRent / hourly).roundedTo(1)
                out.append(Insight(symbol: "clock.fill", title: "Rent takes \(HoursFormat.decimal(hours)) of work a month",
                                   detail: "At your recent take-home rate of \(AUD.string(hourly.roundedTo(2)))/hr.", tone: .neutral))
            }
        }

        let canSave = s.monthIncome + s.expectedShiftNetThisMonth + s.recurringIncomeThisMonth
            - s.monthExpenses - s.billsDueThisMonth - s.averageDailySpend * Decimal(s.daysLeftInMonth)
        out.append(Insight(symbol: "banknote.fill",
                           title: canSave > 0 ? "You could save \(AUD.short(canSave.roundedTo(0))) this month" : "This month is running \(AUD.short(abs(canSave).roundedTo(0))) short",
                           detail: "Income so far and expected pay, minus spending, bills due and your usual daily spend.",
                           tone: canSave > 0 ? .good : .warning))

        if s.monthExpenses > s.monthIncome, s.monthIncome + s.expectedShiftNetThisMonth < s.monthExpenses + s.billsDueThisMonth {
            out.append(Insight(symbol: "exclamationmark.triangle.fill", title: "You're spending more than you earn",
                               detail: "\(AUD.short(s.monthExpenses)) out vs \(AUD.short(s.monthIncome)) in so far this month.", tone: .warning))
        }

        out.append(Insight(symbol: "calendar.badge.clock", title: "Projected month-end balance: \(AUD.short(s.projectedMonthEnd))",
                           detail: "Spending \(AUD.short(s.averageDailySpend))/day for \(s.daysLeftInMonth) more days, after bills and expected pay.",
                           tone: s.projectedMonthEnd >= 0 ? .neutral : .warning))

        if let next = s.upcomingBills.first {
            let f = DateFormatter()
            f.dateFormat = "EEE d MMM"
            out.append(Insight(symbol: "repeat.circle.fill", title: "Next bill: \(next.name), \(AUD.short(next.amount))",
                               detail: "Due \(f.string(from: next.date)). \(s.upcomingBills.count) payments in the next 30 days.", tone: .neutral))
        }
        return out
    }

    /// Take-home pay per paid hour over the last 4 weeks of shifts; falls back to the main employer's base rate.
    static func netHourlyRate(employers: [Employer], shifts: [Shift], holidays: [HolidayInput],
                              now: Date, calendar: Calendar) -> Decimal? {
        let from = calendar.date(byAdding: .day, value: -28, to: calendar.startOfWeek(for: now))!
        var net: Decimal = 0
        var minutes = 0
        for e in employers {
            let est = PayService.estimate(employer: e, shifts: shifts, from: from, to: now, holidays: holidays, calendar: calendar)
            net += est.gross - est.tax
            minutes += est.minutes
        }
        if minutes > 0 { return net / Decimal(minutes: minutes) }
        guard let main = employers.first(where: { $0.isWoolworths }) ?? employers.first else { return nil }
        let pct = main.employmentType.isCasual ? main.ruleSet.ordinaryCasualPercent : main.ruleSet.ordinaryPermanentPercent
        return main.baseRate * pct / 100
    }
}
