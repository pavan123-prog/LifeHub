import Foundation
import SwiftData

/// Time periods the assistant understands. Weeks run Monday to Sunday.
enum AskPeriodKind: String, CaseIterable, Sendable {
    case today, tomorrow, thisWeek, lastWeek, nextWeek, thisMonth, lastMonth

    var label: String {
        switch self {
        case .today: return "today"
        case .tomorrow: return "tomorrow"
        case .thisWeek: return "this week"
        case .lastWeek: return "last week"
        case .nextWeek: return "next week"
        case .thisMonth: return "this month"
        case .lastMonth: return "last month"
        }
    }
}

/// A read-only copy of the user's data, taken when a question is asked.
/// Every number the assistant gives comes from these functions, so the AI never does the maths.
struct AssistantData: Sendable {
    struct Tx: Sendable { var date: Date; var amount: Decimal; var direction: String; var category: String; var payee: String }
    struct ShiftRow: Sendable { var employer: String; var start: Date; var end: Date; var paidMinutes: Int; var gross: Decimal; var tax: Decimal; var status: String; var department: String }
    struct Item: Sendable { var title: String; var category: String; var kind: String; var start: Date; var end: Date; var location: String }
    struct Deadline: Sendable { var course: String; var title: String; var type: String; var due: Date; var weight: Decimal; var done: Bool }
    struct CourseInfo: Sendable { var code: String; var name: String; var classes: [String]; var teaching: String }
    struct Overview: Sendable {
        var balance: Decimal = 0, monthIncome: Decimal = 0, monthSpent: Decimal = 0, expectedPay: Decimal = 0, billsDue: Decimal = 0
        var safeToSpend: Decimal = 0, perDay: Decimal = 0, daysLeft = 0, projected: Decimal = 0
        var bills: [String] = [], budgets: [String] = []
    }

    var now: Date
    var calendar: Calendar
    var transactions: [Tx] = []
    var shifts: [ShiftRow] = []
    var items: [Item] = []
    var clashes: [(date: Date, text: String)] = []
    var deadlines: [Deadline] = []
    var courses: [CourseInfo] = []
    var overview = Overview()

    // MARK: Building

    @MainActor
    static func build(_ context: ModelContext, now: Date = .now, calendar: Calendar = .app) -> AssistantData {
        var d = AssistantData(now: now, calendar: calendar)
        let employers = context.all(Employer.self)
        let shifts = context.all(Shift.self)
        let holidays = context.holidayInputs()
        let txs = context.all(MoneyTransaction.self)

        d.transactions = txs.map { Tx(date: $0.date, amount: $0.amount, direction: $0.direction.rawValue, category: $0.category.label, payee: $0.payee) }

        // Price shifts week by week (overtime depends on the whole week), from 9 weeks back to 5 ahead.
        let thisWeek = calendar.startOfWeek(for: now)
        for back in -9...5 {
            let week = calendar.date(byAdding: .day, value: 7 * back, to: thisWeek)!
            for pay in PayService.weekSummary(employers: employers, shifts: shifts, weekContaining: week, holidays: holidays, calendar: calendar).pays {
                for s in shifts where s.employer?.id == pay.employerID {
                    guard let p = pay.breakdown.pay(for: s.id) else { continue }
                    let tax = pay.gross > 0 ? (pay.tax * p.gross / pay.gross).roundedTo(2) : 0
                    d.shifts.append(ShiftRow(employer: pay.employerName, start: s.payStart, end: s.payEnd, paidMinutes: p.paidMinutes,
                                             gross: p.gross, tax: tax, status: s.status.label, department: s.department))
                }
            }
        }
        d.shifts.sort { $0.start < $1.start }

        let from = calendar.date(byAdding: .day, value: -35, to: calendar.startOfDay(for: now))!
        let to = calendar.date(byAdding: .day, value: 70, to: calendar.startOfDay(for: now))!
        let occ = ScheduleExpander.occurrences(of: context.all(CalendarEvent.self), from: from, to: to, calendar: calendar)
        d.items = occ.map { Item(title: $0.title, category: $0.category.label, kind: $0.kind.label, start: $0.start, end: $0.end, location: $0.location) }
        d.clashes = ConflictDetector.conflicts(in: occ).map { (date: $0.second.start, text: $0.message) }

        d.deadlines = context.all(Assessment.self).map {
            Deadline(course: $0.course?.code ?? "", title: $0.title, type: $0.type, due: $0.due, weight: $0.weight, done: $0.done)
        }.sorted { $0.due < $1.due }
        d.courses = context.all(Course.self).map { c in
            CourseInfo(code: c.code, name: c.name, classes: c.sortedClasses.map { "\($0.type) \($0.timeText)\($0.location.isEmpty ? "" : " at \($0.location)")" },
                       teaching: "\(c.startDate.formatted(.dateTime.day().month(.abbreviated))) to \(c.endDate.formatted(.dateTime.day().month(.abbreviated).year()))")
        }

        let f = FinanceSnapshot(accounts: context.all(Account.self), transactions: txs, recurring: context.all(RecurringItem.self),
                                budgets: context.all(Budget.self), goals: context.all(SavingsGoal.self), employers: employers,
                                shifts: shifts, holidays: holidays, now: now, calendar: calendar)
        d.overview = Overview(balance: f.balance, monthIncome: f.monthIncome, monthSpent: f.monthExpenses, expectedPay: f.expectedShiftNetThisMonth,
                              billsDue: f.billsDueThisMonth, safeToSpend: f.safeToSpend, perDay: f.safeToSpendPerDay, daysLeft: f.daysLeftInMonth,
                              projected: f.projectedMonthEnd,
                              bills: f.upcomingBills.prefix(6).map { "\($0.name) \(AUD.string($0.amount)) due \(Self.day($0.date))" },
                              budgets: f.budgets.map { "\($0.budget.category.label): \(AUD.string($0.spent)) of \(AUD.string($0.budget.limit)) this \($0.budget.period == .weekly ? "week" : "month")" })
        return d
    }

    // MARK: Periods and formatting

    func range(_ p: AskPeriodKind) -> Range<Date> {
        let today = calendar.startOfDay(for: now)
        let week = calendar.startOfWeek(for: now)
        let month = calendar.dateInterval(of: .month, for: now)!
        func days(_ n: Int, _ d: Date) -> Date { calendar.date(byAdding: .day, value: n, to: d)! }
        switch p {
        case .today: return today..<days(1, today)
        case .tomorrow: return days(1, today)..<days(2, today)
        case .thisWeek: return week..<days(7, week)
        case .lastWeek: return days(-7, week)..<week
        case .nextWeek: return days(7, week)..<days(14, week)
        case .thisMonth: return month.start..<month.end
        case .lastMonth:
            let start = calendar.date(byAdding: .month, value: -1, to: month.start)!
            return start..<month.start
        }
    }

    static func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    func header(_ p: AskPeriodKind) -> String {
        let r = range(p)
        let last = calendar.date(byAdding: .day, value: -1, to: r.upperBound)!
        return calendar.isDate(r.lowerBound, inSameDayAs: last) ? "\(p.label) (\(Self.day(r.lowerBound)))" : "\(p.label) (\(Self.day(r.lowerBound)) to \(Self.day(last)))"
    }

    // MARK: Answers (used as AI tools and as quick answers without AI)

    func spending(_ p: AskPeriodKind, category: String? = nil) -> String {
        let r = range(p)
        let cat = category?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        let list = transactions.filter { $0.direction == "expense" && r.contains($0.date) && (cat.isEmpty || $0.category.lowercased().contains(cat)) }
        guard !list.isEmpty else { return "No spending recorded \(header(p))\(cat.isEmpty ? "" : " in \(category ?? "")")." }
        let total = list.reduce(Decimal(0)) { $0 + $1.amount }
        var byCat: [String: Decimal] = [:]
        var byPayee: [String: Decimal] = [:]
        for t in list {
            byCat[t.category, default: 0] += t.amount
            byPayee[t.payee.isEmpty ? t.category : t.payee, default: 0] += t.amount
        }
        let cats = byCat.sorted { $0.value > $1.value }.map { "\($0.key) \(AUD.string($0.value))" }.joined(separator: "; ")
        let payees = byPayee.sorted { $0.value > $1.value }.prefix(5).map { "\($0.key) \(AUD.string($0.value))" }.joined(separator: "; ")
        return "Spent \(header(p)): \(AUD.string(total)) across \(list.count) expense\(list.count == 1 ? "" : "s").\nBy category: \(cats).\nBiggest payees: \(payees)."
    }

    func income(_ p: AskPeriodKind) -> String {
        let r = range(p)
        let received = transactions.filter { $0.direction == "income" && r.contains($0.date) }
        let total = received.reduce(Decimal(0)) { $0 + $1.amount }
        var lines = ["Income received \(header(p)): \(AUD.string(total))" + (received.isEmpty ? " (nothing recorded)." : " from " + received.map { "\($0.payee.isEmpty ? $0.category : $0.payee) \(AUD.string($0.amount)) on \(Self.day($0.date))" }.joined(separator: "; ") + ".")]
        let work = shifts.filter { r.contains($0.start) }
        if !work.isEmpty {
            var byEmployer: [String: (gross: Decimal, tax: Decimal, n: Int)] = [:]
            for s in work { let v = byEmployer[s.employer] ?? (0, 0, 0); byEmployer[s.employer] = (v.gross + s.gross, v.tax + s.tax, v.n + 1) }
            let est = byEmployer.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.n) shift\($0.value.n == 1 ? "" : "s"), \(AUD.string($0.value.gross)) gross, about \(AUD.string($0.value.gross - $0.value.tax)) after estimated tax" }
            let g = work.reduce(Decimal(0)) { $0 + $1.gross }, t = work.reduce(Decimal(0)) { $0 + $1.tax }
            lines.append("Estimated pay for shifts worked or rostered \(p.label): \(AUD.string(g)) gross, \(AUD.string(g - t)) net. " + est.joined(separator: "; ") + ". It may be paid in a later week.")
        }
        return lines.joined(separator: "\n")
    }

    func shiftList(_ p: AskPeriodKind, employer: String? = nil) -> String {
        let r = range(p)
        let name = employer?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        let list = shifts.filter { r.contains($0.start) && (name.isEmpty || $0.employer.lowercased().contains(name)) }
        guard !list.isEmpty else { return "No shifts \(header(p))\(name.isEmpty ? "" : " at \(employer ?? "")")." }
        let rows = list.prefix(20).map { "\($0.employer) \(Self.day($0.start)) \(Self.time($0.start))–\(Self.time($0.end)), \(HoursFormat.string(minutes: $0.paidMinutes)) paid, est. \(AUD.string($0.gross)) (\($0.status.lowercased()))" }
        let mins = list.reduce(0) { $0 + $1.paidMinutes }, g = list.reduce(Decimal(0)) { $0 + $1.gross }
        return "Shifts \(header(p)): \(list.count), \(HoursFormat.string(minutes: mins)) paid, \(AUD.string(g)) estimated gross.\n" + rows.joined(separator: "\n")
    }

    func schedule(_ p: AskPeriodKind) -> String {
        let r = range(p)
        let list = items.filter { $0.end > r.lowerBound && $0.start < r.upperBound }
        let clash = clashes.filter { r.contains($0.date) }.map(\.text)
        guard !list.isEmpty else { return "Nothing on the calendar \(header(p))." }
        let rows = list.prefix(25).map { i -> String in
            let when = i.start == i.end ? "due \(Self.time(i.start))" : "\(Self.time(i.start))–\(Self.time(i.end))"
            return "\(Self.day(i.start)) \(when): \(i.title) [\(i.kind)]\(i.location.isEmpty ? "" : " at \(i.location)")"
        }
        return "Calendar \(header(p)):\n" + rows.joined(separator: "\n") + (clash.isEmpty ? "\nNo clashes." : "\nClashes: " + clash.joined(separator: "; "))
    }

    func upcomingDeadlines(days: Int = 30) -> String {
        let end = calendar.date(byAdding: .day, value: max(1, min(days, 180)), to: now)!
        let list = deadlines.filter { !$0.done && $0.due >= calendar.startOfDay(for: now) && $0.due < end }
        guard !list.isEmpty else { return "No assignments, quizzes or exams due in the next \(days) days." }
        return "Due in the next \(days) days:\n" + list.prefix(15).map { d -> String in
            let left = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d.due)).day ?? 0
            return "\(d.course) \(d.title) (\(d.type)\(d.weight > 0 ? ", \(NSDecimalNumber(decimal: d.weight).stringValue)%" : "")): \(Self.day(d.due)) \(Self.time(d.due)), \(left == 0 ? "today" : left == 1 ? "tomorrow" : "in \(left) days")"
        }.joined(separator: "\n")
    }

    func courseList(_ filter: String? = nil) -> String {
        let f = filter?.lowercased().trimmingCharacters(in: .whitespaces) ?? ""
        let list = courses.filter { f.isEmpty || $0.code.lowercased().contains(f) || $0.name.lowercased().contains(f) }
        guard !list.isEmpty else { return courses.isEmpty ? "No courses added yet." : "No course matches \"\(filter ?? "")\"." }
        return list.map { "\($0.code)\($0.name.isEmpty ? "" : " – \($0.name)"), classes \($0.teaching): " + ($0.classes.isEmpty ? "none entered" : $0.classes.joined(separator: "; ")) }.joined(separator: "\n")
    }

    func moneyOverview() -> String {
        let o = overview
        return """
        Balance: \(AUD.string(o.balance)). This month: \(AUD.string(o.monthIncome)) in, \(AUD.string(o.monthSpent)) spent.
        Safe to spend until month end: \(AUD.string(o.safeToSpend)) (\(AUD.string(o.perDay)) a day for \(o.daysLeft) days), after \(AUD.string(o.billsDue)) of bills and with \(AUD.string(o.expectedPay)) expected pay.
        Projected month-end balance: \(AUD.string(o.projected)).
        Upcoming bills: \(o.bills.isEmpty ? "none set up" : o.bills.joined(separator: "; ")).
        Budgets: \(o.budgets.isEmpty ? "none set up" : o.budgets.joined(separator: "; ")).
        """
    }
}

/// Answers common questions straight from the data, with no AI. Used when Apple Intelligence is off or unavailable.
enum QuickAnswer {
    static func period(in q: String) -> AskPeriodKind {
        let s = q.lowercased()
        if s.contains("last month") { return .lastMonth }
        if s.contains("month") { return .thisMonth }
        if s.contains("last week") { return .lastWeek }
        if s.contains("next week") { return .nextWeek }
        if s.contains("tomorrow") { return .tomorrow }
        if s.contains("today") { return .today }
        return .thisWeek
    }

    static func answer(_ q: String, data: AssistantData) -> String? {
        let s = q.lowercased()
        let p = period(in: s)
        func has(_ words: [String]) -> Bool { words.contains { s.contains($0) } }
        if has(["deadline", "assignment", "exam", "quiz", "due"]) { return data.upcomingDeadlines(days: 30) }
        if has(["clash", "conflict", "overlap"]) { return data.schedule(p) }
        if has(["safe to spend", "per day", "balance", "bill", "budget", "afford", "end of the month", "month end"]) { return data.moneyOverview() }
        if has(["spend", "spent", "expense", "cost"]) { return data.spending(p) }
        if has(["income", "earn", "paid", "pay", "salary", "wage"]) { return data.income(p) }
        if has(["shift", "work", "hours", "roster"]) { return data.shiftList(p) }
        if has(["class", "lecture", "tutorial", "course", "uni", "timetable"]) { return s.contains("course") ? data.courseList() : data.schedule(p) }
        if has(["calendar", "schedule", "plan", "busy", "free"]) { return data.schedule(p) }
        return nil
    }
}
