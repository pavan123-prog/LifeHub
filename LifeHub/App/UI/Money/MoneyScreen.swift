import SwiftUI
import SwiftData
import Charts

struct MoneyScreen: View {
    @EnvironmentObject private var router: Router
    @Query private var accounts: [Account]
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query private var recurring: [RecurringItem]
    @Query private var budgets: [Budget]
    @Query private var goals: [SavingsGoal]
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query private var shifts: [Shift]
    @Query private var holidays: [PublicHoliday]
    @State private var editing: MoneyTransaction?

    var body: some View {
        NavigationStack {
            let f = FinanceSnapshot(accounts: accounts, transactions: transactions, recurring: recurring, budgets: budgets,
                                    goals: goals, employers: employers, shifts: shifts, holidays: holidays.map(\.input))
            ScrollView {
                VStack(spacing: DS.spacing) {
                    balanceCard(f)
                    safeToSpendCard(f)
                    incomeVsExpensesCard(f)
                    if !f.categoryBreakdown.isEmpty { breakdownCard(f) }
                    weeklyTrendCard(f)
                    if !f.budgets.isEmpty { budgetsCard(f) }
                    billsCard(f)
                    insightsCard(f)
                    recentCard
                    linksCard
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Money")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { QuickAddMenu() } }
            .sheet(item: $editing) { TransactionFormView(transaction: $0, direction: $0.direction) }
        }
    }

    private func balanceCard(_ f: FinanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Balance", symbol: "building.columns.fill", tint: .blue, trailing: f.fyLabel)
            Text(f.balance.aud).font(.largeTitle.bold()).contentTransition(.numericText())
            HStack {
                StatTile(label: "Income this month", value: f.monthIncome.audShort, tint: .green)
                StatTile(label: "Spent this month", value: f.monthExpenses.audShort, tint: .red)
                StatTile(label: "Savings", value: f.savingsBalance.audShort, tint: .blue)
            }
        }
        .card()
    }

    private func safeToSpendCard(_ f: FinanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(title: "Safe to spend until month end", symbol: "checkmark.shield.fill", tint: .green)
            HStack(alignment: .firstTextBaseline) {
                Text(f.safeToSpend.aud).font(.title.bold())
                Text("· \(f.safeToSpendPerDay.audShort)/day for \(f.daysLeftInMonth) days").foregroundStyle(.secondary)
            }
            Text("Everyday balance \(f.everydayBalance.audShort) + expected pay \(f.expectedShiftNetThisMonth.audShort)\(f.recurringIncomeThisMonth > 0 ? " + other income \(f.recurringIncomeThisMonth.audShort)" : "") − bills due \(f.billsDueThisMonth.audShort).")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("Projected month-end")
                Spacer()
                Text(f.projectedMonthEnd.aud).foregroundStyle(f.projectedMonthEnd < 0 ? .red : .primary).fontWeight(.semibold)
            }
            .font(.subheadline)
        }
        .card()
    }

    private func incomeVsExpensesCard(_ f: FinanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Income vs expenses", symbol: "chart.bar.fill", tint: .indigo, trailing: "6 months")
            Chart {
                ForEach(f.monthlyHistory) { m in
                    BarMark(x: .value("Month", m.label), y: .value("Amount", m.income.asDouble))
                        .foregroundStyle(by: .value("Type", "Income"))
                        .position(by: .value("Type", "Income"))
                    BarMark(x: .value("Month", m.label), y: .value("Amount", m.expenses.asDouble))
                        .foregroundStyle(by: .value("Type", "Expenses"))
                        .position(by: .value("Type", "Expenses"))
                }
            }
            .chartForegroundStyleScale(["Income": Color.green, "Expenses": Color.red])
            .chartYAxis { AxisMarks(format: .currency(code: "AUD").precision(.fractionLength(0))) }
            .frame(height: 180)
        }
        .card()
    }

    private func breakdownCard(_ f: FinanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Where it went this month", symbol: "chart.pie.fill", tint: .orange)
            HStack(alignment: .center, spacing: 16) {
                Chart(f.categoryBreakdown) { c in
                    SectorMark(angle: .value("Amount", c.amount.asDouble), innerRadius: .ratio(0.6), angularInset: 1.5)
                        .foregroundStyle(c.category.color)
                        .cornerRadius(3)
                }
                .frame(width: 130, height: 130)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(f.categoryBreakdown.prefix(6)) { c in
                        HStack(spacing: 6) {
                            CategoryDot(color: c.category.color, size: 8)
                            Text(c.category.label).font(.caption)
                            Spacer()
                            Text(c.amount.audShort).font(.caption.monospacedDigit())
                        }
                    }
                }
            }
        }
        .card()
    }

    private func weeklyTrendCard(_ f: FinanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Weekly spending", symbol: "chart.line.uptrend.xyaxis", tint: .pink, trailing: "8 weeks")
            Chart(f.weeklySpending) { w in
                LineMark(x: .value("Week", w.start), y: .value("Spent", w.expenses.asDouble))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(.pink)
                AreaMark(x: .value("Week", w.start), y: .value("Spent", w.expenses.asDouble))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(.pink.opacity(0.12))
                PointMark(x: .value("Week", w.start), y: .value("Spent", w.expenses.asDouble))
                    .foregroundStyle(.pink).symbolSize(20)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
            .chartYAxis { AxisMarks(format: .currency(code: "AUD").precision(.fractionLength(0))) }
            .frame(height: 150)
            Text("About \(f.averageDailySpend.audShort) a day on everyday spending (last 4 weeks, bills not included).")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private func budgetsCard(_ f: FinanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Budgets", symbol: "gauge.with.dots.needle.50percent", tint: .teal)
            ForEach(f.budgets) { b in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label(b.budget.category.label, systemImage: b.budget.category.symbol).font(.subheadline)
                        Spacer()
                        Text("\(b.spent.audShort) / \(b.budget.limit.audShort)").font(.caption.monospacedDigit())
                            .foregroundStyle(b.isOver ? .red : .secondary)
                    }
                    ProgressBar(fraction: b.fraction, tint: b.isOver ? .red : b.isNearLimit ? .orange : b.budget.category.color)
                    Text(b.isOver ? "\(abs(b.remaining).audShort) over this \(b.budget.period == .weekly ? "week" : "month")"
                                  : "\(b.remaining.audShort) left this \(b.budget.period == .weekly ? "week" : "month")")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .card()
    }

    private func billsCard(_ f: FinanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Upcoming bills", symbol: "calendar.badge.clock", tint: .red, trailing: "30 days")
            if f.upcomingBills.isEmpty {
                Text("No recurring bills set up. Add rent and subscriptions under Recurring.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(f.upcomingBills.prefix(6)) { b in
                HStack {
                    Image(systemName: b.category.symbol).foregroundStyle(b.category.color).frame(width: 22)
                    VStack(alignment: .leading) {
                        Text(b.name).font(.subheadline)
                        Text(b.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(b.amount.aud).font(.subheadline.monospacedDigit())
                }
            }
        }
        .card()
    }

    private func insightsCard(_ f: FinanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Insights", symbol: "lightbulb.fill", tint: .yellow)
            ForEach(f.insights) { i in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: i.symbol)
                        .foregroundStyle(i.tone == .warning ? .red : i.tone == .good ? .green : .accentColor)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.title).font(.subheadline.weight(.semibold))
                        Text(i.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .card()
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Recent", symbol: "list.bullet", tint: .gray)
            if transactions.isEmpty {
                EmptyStateView(symbol: "tray", title: "No transactions yet", message: "Add an expense or import a bank CSV.",
                               actionTitle: "Add expense") { router.sheet = .newTransaction(.expense) }
            }
            ForEach(transactions.prefix(6)) { t in
                Button { editing = t } label: { TransactionRow(transaction: t) }.buttonStyle(.plain)
            }
        }
        .card()
    }

    private var linksCard: some View {
        VStack(spacing: 0) {
            link("All transactions", "list.bullet.rectangle") { TransactionsListView() }
            Divider()
            link("Budgets & savings goals", "target") { BudgetsView() }
            Divider()
            link("Recurring payments", "repeat") { RecurringView() }
            Divider()
            link("Accounts", "building.columns") { AccountsView() }
            Divider()
            link("Import bank CSV", "square.and.arrow.down") { CSVImportView() }
        }
        .card()
    }

    private func link<D: View>(_ title: String, _ symbol: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink(destination: destination) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct TransactionRow: View {
    var transaction: MoneyTransaction
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transaction.category.symbol)
                .foregroundStyle(transaction.direction == .income ? .green : transaction.category.color)
                .frame(width: 30, height: 30)
                .background((transaction.direction == .income ? Color.green : transaction.category.color).opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.payee.isEmpty ? transaction.category.label : transaction.payee).font(.subheadline).lineLimit(1)
                Text("\(transaction.category.label) · \(transaction.date.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text((transaction.direction == .income || transaction.isTransferIn ? "+" : "−") + transaction.amount.aud)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(transaction.direction == .income ? .green : .primary)
        }
    }
}
