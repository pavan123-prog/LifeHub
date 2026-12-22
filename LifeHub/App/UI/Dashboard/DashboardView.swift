import SwiftUI
import SwiftData

struct DashboardView: View {
    @EnvironmentObject private var router: Router
    @Query(sort: \CalendarEvent.start) private var events: [CalendarEvent]
    @Query(sort: \Shift.start) private var shifts: [Shift]
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query private var holidays: [PublicHoliday]
    @Query private var transactions: [MoneyTransaction]
    @Query private var accounts: [Account]
    @Query private var recurring: [RecurringItem]
    @Query private var budgets: [Budget]
    @Query private var goals: [SavingsGoal]

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let now = context.date
                let data = DashboardData(now: now, events: events, shifts: shifts, employers: employers,
                                         holidays: holidays.map(\.input), transactions: transactions, accounts: accounts,
                                         recurring: recurring, budgets: budgets, goals: goals)
                ScrollView {
                    VStack(spacing: DS.spacing) {
                        header(now)
                        quickAdd
                        if let next = data.next { NextUpCard(occurrence: next, now: now) }
                        if !data.alerts.isEmpty { AlertsCard(alerts: data.alerts) }
                        TodayCard(today: data.today, conflictIDs: data.conflictIDs)
                        HStack(alignment: .top, spacing: DS.spacing) {
                            Button { router.tab = .work } label: { WeekPayCard(week: data.week) }.buttonStyle(.plain)
                            Button { router.tab = .money } label: { MonthMoneyCard(finance: data.finance) }.buttonStyle(.plain)
                        }
                        UpcomingCard(upcoming: data.upcoming, conflictIDs: data.conflictIDs)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
                .background(Color(.systemGroupedBackground))
            }
            .navigationTitle("LifeHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { router.sheet = .ask } label: { Label("Ask", systemImage: "sparkles") }
                        .labelStyle(.titleAndIcon)
                        .accessibilityLabel("Ask LifeHub")
                }
                ToolbarItem(placement: .topBarTrailing) { QuickAddMenu() }
            }
        }
    }

    private func header(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(now.formatted(.dateTime.weekday(.wide))).font(.largeTitle.bold())
            Text(now.formatted(.dateTime.day().month(.wide).year())).font(.title3).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var quickAdd: some View {
        HStack(spacing: 10) {
            QuickButton(title: "Shift", symbol: "cart.fill", tint: .green) { router.sheet = .newShift(nil) }
            QuickButton(title: "Event", symbol: "calendar.badge.plus", tint: .blue) { router.sheet = .newEvent(nil) }
            QuickButton(title: "Expense", symbol: "minus.circle.fill", tint: .red) { router.sheet = .newTransaction(.expense) }
        }
    }
}

struct QuickButton: View {
    var title: String
    var symbol: String
    var tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(title)")
    }
}

/// Everything the dashboard shows, worked out from the raw records.
struct DashboardData {
    struct Alert: Identifiable {
        var id: String
        var symbol: String
        var text: String
        var color: Color
    }

    var next: Occurrence?
    var today: [Occurrence]
    var upcoming: [Occurrence]
    var conflictIDs: Set<String>
    var alerts: [Alert]
    var week: WeekSummary
    var finance: FinanceSnapshot

    init(now: Date, events: [CalendarEvent], shifts: [Shift], employers: [Employer], holidays: [HolidayInput],
         transactions: [MoneyTransaction], accounts: [Account], recurring: [RecurringItem], budgets: [Budget], goals: [SavingsGoal]) {
        let cal = Calendar.app
        let startToday = cal.startOfDay(for: now)
        let endToday = cal.date(byAdding: .day, value: 1, to: startToday)!
        let horizon = cal.date(byAdding: .day, value: 14, to: startToday)!
        let all = ScheduleExpander.occurrences(of: events, from: startToday, to: horizon)
        today = all.filter { $0.start < endToday }
        next = all.first { !$0.isAllDay && $0.end > now }
        let weekAhead = cal.date(byAdding: .day, value: 7, to: endToday)!
        upcoming = Array(all.filter { $0.start >= endToday && $0.start < weekAhead }.prefix(8))
        let conflicts = ConflictDetector.conflicts(in: all)
        conflictIDs = Set(conflicts.flatMap { [$0.first.id, $0.second.id] })

        week = PayService.weekSummary(employers: employers, shifts: shifts, weekContaining: now, holidays: holidays)
        finance = FinanceSnapshot(accounts: accounts, transactions: transactions, recurring: recurring, budgets: budgets,
                                  goals: goals, employers: employers, shifts: shifts, holidays: holidays, now: now)

        var a: [Alert] = []
        for c in conflicts.prefix(3) {
            a.append(Alert(id: c.id, symbol: c.kind == .overlap ? "exclamationmark.triangle.fill" : "figure.walk",
                           text: "\(c.first.start.formatted(.dateTime.weekday().day().month())): \(c.message)",
                           color: c.severity == .high ? .red : .orange))
        }
        let weekAheadDate = cal.date(byAdding: .day, value: 8, to: startToday)!
        for d in all where (d.kind == .assignment || d.kind == .exam) && d.end >= now && d.start < weekAheadDate && !d.title.hasPrefix("✓") {
            let days = cal.dateComponents([.day], from: startToday, to: cal.startOfDay(for: d.start)).day ?? 0
            a.append(Alert(id: "due-\(d.id)", symbol: d.kind == .exam ? "pencil.and.list.clipboard" : "doc.text.fill",
                           text: "\(d.title) \(d.kind == .exam ? "exam" : "due") \(days == 0 ? "today" : days == 1 ? "tomorrow" : d.start.formatted(.dateTime.weekday(.wide)))",
                           color: days <= 2 ? .red : .orange))
        }
        for b in finance.upcomingBills where b.date < cal.date(byAdding: .day, value: 3, to: startToday)! {
            a.append(Alert(id: b.id, symbol: "calendar.badge.exclamationmark",
                           text: "\(b.name) \(b.amount.aud) due \(b.date.formatted(.relative(presentation: .named)))", color: .orange))
        }
        for s in finance.budgets where s.isNearLimit {
            a.append(Alert(id: "budget-\(s.id)", symbol: "chart.pie.fill",
                           text: "\(s.budget.category.label): \(s.spent.audShort) of \(s.budget.limit.audShort) \(s.isOver ? "— over budget" : "used")",
                           color: s.isOver ? .red : .orange))
        }
        let missed = shifts.filter { $0.missedClockIn || $0.missedClockOut }.filter { $0.start > cal.date(byAdding: .day, value: -14, to: now)! }
        if !missed.isEmpty {
            a.append(Alert(id: "missed", symbol: "clock.badge.exclamationmark",
                           text: "\(missed.count) shift\(missed.count == 1 ? "" : "s") with a missed clock-in or out — tell your manager so you're paid", color: .orange))
        }
        let unconfirmed = shifts.filter { $0.status == .scheduled && $0.end < now && $0.end > cal.date(byAdding: .day, value: -7, to: now)! }
        if !unconfirmed.isEmpty {
            a.append(Alert(id: "confirm", symbol: "checkmark.circle",
                           text: "Confirm \(unconfirmed.count) past shift\(unconfirmed.count == 1 ? "" : "s") as worked", color: .blue))
        }
        alerts = a
    }
}

struct NextUpCard: View {
    var occurrence: Occurrence
    var now: Date
    var body: some View {
        let inProgress = occurrence.start <= now
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: inProgress ? "Happening now" : "Next up", symbol: occurrence.category.symbol, tint: occurrence.category.color)
            Text(occurrence.title).font(.title2.weight(.semibold)).lineLimit(2)
            HStack {
                Label(occurrence.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()), systemImage: "clock")
                if !occurrence.location.isEmpty { Label(occurrence.location, systemImage: "mappin").lineLimit(1) }
            }
            .font(.subheadline).foregroundStyle(.secondary)
            Group {
                if inProgress {
                    Text("Ends ") + Text(occurrence.end, style: .relative) + Text(" from now")
                } else {
                    Text("Starts in ") + Text(occurrence.start, style: .relative)
                }
            }
            .font(.headline).foregroundStyle(occurrence.category.color)
            if occurrence.travelMinutes > 0 && !inProgress {
                let leave = occurrence.start.addingTimeInterval(-Double(occurrence.travelMinutes) * 60)
                Label("Leave by \(leave.formatted(date: .omitted, time: .shortened)) (\(occurrence.travelMinutes) min travel)", systemImage: "figure.walk")
                    .font(.caption).foregroundStyle(leave < now ? .red : .secondary)
            }
        }
        .card()
    }
}

struct AlertsCard: View {
    var alerts: [DashboardData.Alert]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Needs attention", symbol: "bell.badge.fill", tint: .red)
            ForEach(alerts) { a in
                Label { Text(a.text).font(.subheadline) } icon: { Image(systemName: a.symbol).foregroundStyle(a.color) }
            }
        }
        .card()
    }
}

struct TodayCard: View {
    var today: [Occurrence]
    var conflictIDs: Set<String>
    @EnvironmentObject private var router: Router
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Today", symbol: "sun.max.fill", tint: .orange, trailing: today.isEmpty ? nil : "\(today.count)")
            if today.isEmpty {
                Text("Nothing scheduled today.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(today) { OccurrenceRow(occurrence: $0, hasConflict: conflictIDs.contains($0.id)) }
            }
        }
        .card()
    }
}

struct WeekPayCard: View {
    var week: WeekSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(title: "This week", symbol: "cart.fill", tint: .green)
            Text(week.gross.audShort).font(.title2.weight(.bold)).contentTransition(.numericText())
            Text("\(HoursFormat.string(minutes: week.paidMinutes)) · est. net \(week.net.audShort)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }
}

struct MonthMoneyCard: View {
    var finance: FinanceSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(title: "This month", symbol: "dollarsign.circle.fill", tint: .blue)
            HStack(spacing: 4) {
                Image(systemName: "arrow.down").foregroundStyle(.green)
                Text(finance.monthIncome.audShort)
            }.font(.subheadline.weight(.semibold))
            HStack(spacing: 4) {
                Image(systemName: "arrow.up").foregroundStyle(.red)
                Text(finance.monthExpenses.audShort)
            }.font(.subheadline.weight(.semibold))
            Text("\(finance.safeToSpendPerDay.audShort)/day to spend").font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }
}

struct UpcomingCard: View {
    var upcoming: [Occurrence]
    var conflictIDs: Set<String>
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Coming up", symbol: "calendar", tint: .purple)
            if upcoming.isEmpty {
                Text("Nothing in the next 7 days.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(upcoming) { OccurrenceRow(occurrence: $0, showDate: true, hasConflict: conflictIDs.contains($0.id)) }
            }
        }
        .card()
    }
}
