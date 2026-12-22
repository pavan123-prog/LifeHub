import SwiftUI
import SwiftData

struct BudgetsView: View {
    @Environment(\.modelContext) private var context
    @Query private var budgets: [Budget]
    @Query(sort: \SavingsGoal.createdAt) private var goals: [SavingsGoal]
    @Query private var transactions: [MoneyTransaction]
    @Query private var recurring: [RecurringItem]
    @State private var newCategory: MoneyCategory = .groceries
    @State private var newPeriod: BudgetPeriod = .weekly
    @State private var newLimit: Decimal = 0
    @State private var goalName = ""
    @State private var goalTarget: Decimal = 0
    @State private var contributeTo: SavingsGoal?

    var body: some View {
        let f = FinanceSnapshot(accounts: [], transactions: transactions, recurring: recurring, budgets: budgets,
                                goals: goals, employers: [], shifts: [], holidays: [])
        Form {
            Section {
                ForEach(f.budgets) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label(s.budget.category.label, systemImage: s.budget.category.symbol)
                            Spacer()
                            Text("\(s.spent.audShort) of \(s.budget.limit.audShort) / \(s.budget.period == .weekly ? "wk" : "mo")")
                                .font(.caption.monospacedDigit()).foregroundStyle(s.isOver ? .red : .secondary)
                        }
                        ProgressBar(fraction: s.fraction, tint: s.isOver ? .red : s.isNearLimit ? .orange : .green)
                        Stepper("Alert at \(s.budget.alertPercent)%", value: Binding(get: { s.budget.alertPercent },
                                                                                     set: { s.budget.alertPercent = $0; try? context.save() }),
                                in: 50...100, step: 5)
                            .font(.caption)
                    }
                }
                .onDelete { idx in
                    for i in idx { context.delete(f.budgets[i].budget) }
                    AppCoordinator.afterChange(context)
                }
            } header: { Text("Spending limits") }

            Section("Add a limit") {
                Picker("Category", selection: $newCategory) {
                    ForEach(MoneyCategory.expenseCases) { Text($0.label).tag($0) }
                }
                Picker("Per", selection: $newPeriod) {
                    ForEach(BudgetPeriod.allCases) { Text($0 == .weekly ? "Week" : "Month").tag($0) }
                }
                .pickerStyle(.segmented)
                MoneyField(title: "Limit", value: $newLimit)
                Button("Add limit") {
                    context.insert(Budget(category: newCategory, period: newPeriod, limit: newLimit))
                    newLimit = 0
                    AppCoordinator.afterChange(context)
                }
                .disabled(newLimit <= 0)
            }

            Section {
                ForEach(goals) { g in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label(g.name, systemImage: g.isEmergencyFund ? "lifepreserver.fill" : "target")
                            Spacer()
                            Text("\(g.saved.audShort) / \((g.isEmergencyFund && g.target == 0 ? f.emergencyTarget : g.target).audShort)")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        let target = g.isEmergencyFund && g.target == 0 ? f.emergencyTarget : g.target
                        ProgressBar(fraction: target > 0 ? (g.saved / target).asDouble : 0, tint: g.isEmergencyFund ? .teal : .blue)
                        if g.isEmergencyFund {
                            Text(g.target == 0 ? "Suggested target: 3 months of essentials (\(f.emergencyTarget.audShort)). Set your own below."
                                               : "Aim: 3 months of essentials, about \(f.emergencyTarget.audShort).")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        if let d = g.deadline, target > g.saved {
                            let weeks = max(1, (Calendar.app.dateComponents([.weekOfYear], from: .now, to: d).weekOfYear ?? 1))
                            Text("Save \(((target - g.saved) / Decimal(weeks)).roundedTo(2).audShort) a week to reach it by \(d.formatted(date: .abbreviated, time: .omitted)).")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        HStack {
                            Button("Add money") { contributeTo = g }.buttonStyle(.bordered).font(.caption)
                            NavigationLink("Edit") { GoalEditView(goal: g) }.font(.caption)
                        }
                    }
                }
                .onDelete { idx in
                    for i in idx { context.delete(goals[i]) }
                    AppCoordinator.afterChange(context)
                }
            } header: { Text("Savings goals") }

            Section("New goal") {
                TextField("Goal name", text: $goalName)
                MoneyField(title: "Target", value: $goalTarget)
                Button("Add goal") {
                    context.insert(SavingsGoal(name: goalName, target: goalTarget))
                    goalName = ""; goalTarget = 0
                    AppCoordinator.afterChange(context)
                }
                .disabled(goalName.isEmpty || goalTarget <= 0)
            }
        }
        .navigationTitle("Budgets & goals")
        .sheet(item: $contributeTo) { ContributionSheet(goal: $0) }
    }
}

struct ContributionSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var goal: SavingsGoal
    @State private var amount: Decimal = 0
    var body: some View {
        NavigationStack {
            Form {
                MoneyField(title: "Amount", value: $amount)
                Text("Saved so far: \(goal.saved.aud)").foregroundStyle(.secondary)
            }
            .navigationTitle(goal.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { goal.saved += amount; AppCoordinator.afterChange(context); dismiss() }.disabled(amount == 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct GoalEditView: View {
    @Environment(\.modelContext) private var context
    @Bindable var goal: SavingsGoal
    var body: some View {
        Form {
            TextField("Name", text: $goal.name)
            MoneyField(title: "Target", value: $goal.target)
            MoneyField(title: "Saved", value: $goal.saved)
            Toggle("Has a deadline", isOn: Binding(get: { goal.deadline != nil },
                                                   set: { goal.deadline = $0 ? (goal.deadline ?? .now.addingTimeInterval(86400 * 90)) : nil }))
            if goal.deadline != nil {
                DatePicker("Deadline", selection: Binding(get: { goal.deadline ?? .now }, set: { goal.deadline = $0 }), displayedComponents: .date)
            }
            Toggle("Emergency fund", isOn: $goal.isEmergencyFund)
        }
        .navigationTitle(goal.name)
        .onDisappear { AppCoordinator.afterChange(context) }
    }
}

struct RecurringView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RecurringItem.nextDate) private var items: [RecurringItem]
    @State private var editing: RecurringItem?
    @State private var adding = false

    var body: some View {
        List {
            if items.isEmpty {
                EmptyStateView(symbol: "repeat", title: "No recurring payments",
                               message: "Add rent, your phone plan and subscriptions so they're counted before you spend.",
                               actionTitle: "Add one") { adding = true }
            }
            ForEach(items) { r in
                Button { editing = r } label: {
                    HStack {
                        Image(systemName: r.category.symbol).foregroundStyle(r.category.color).frame(width: 24)
                        VStack(alignment: .leading) {
                            Text(r.name).font(.subheadline)
                            Text("\(r.frequency.label) · next \(r.nextDate.formatted(.dateTime.day().month(.abbreviated)))\(r.active ? "" : " · paused")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text((r.direction == .income ? "+" : "") + r.amount.aud).monospacedDigit()
                            .foregroundStyle(r.direction == .income ? .green : .primary)
                    }
                }
                .buttonStyle(.plain)
            }
            .onDelete { idx in
                for i in idx { context.delete(items[i]) }
                AppCoordinator.afterChange(context)
            }
            if !items.isEmpty {
                let monthly = items.filter { $0.active && $0.direction == .expense }.reduce(Decimal(0)) { $0 + $1.amount * $1.frequency.perMonthFactor }
                Section { LabeledContent("Bills per month (average)", value: monthly.roundedTo(2).aud) }
            }
        }
        .navigationTitle("Recurring")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") } }
        .sheet(isPresented: $adding) { RecurringFormView(item: nil) }
        .sheet(item: $editing) { RecurringFormView(item: $0) }
    }
}

struct RecurringFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let item: RecurringItem?
    @State private var name = ""
    @State private var amount: Decimal = 0
    @State private var direction: Direction = .expense
    @State private var category: MoneyCategory = .rent
    @State private var frequency: Frequency = .weekly
    @State private var nextDate = Date()
    @State private var isBill = true
    @State private var autoCreate = true
    @State private var remindDays = 2
    @State private var active = true
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. Rent – Scape)", text: $name)
                Picker("Type", selection: $direction) {
                    Text("Bill / expense").tag(Direction.expense)
                    Text("Income").tag(Direction.income)
                }
                .pickerStyle(.segmented)
                MoneyField(title: "Amount", value: $amount)
                Picker("Category", selection: $category) {
                    ForEach(direction == .income ? MoneyCategory.incomeCases : MoneyCategory.expenseCases) { Text($0.label).tag($0) }
                }
                Picker("Every", selection: $frequency) { ForEach(Frequency.allCases) { Text($0.label).tag($0) } }
                DatePicker("Next due", selection: $nextDate, displayedComponents: .date)
                Toggle("Add automatically on the due date", isOn: $autoCreate)
                if direction == .expense {
                    Toggle("Remind me", isOn: $isBill)
                    if isBill { Stepper("\(remindDays) day\(remindDays == 1 ? "" : "s") before", value: $remindDays, in: 0...14) }
                }
                Toggle("Active", isOn: $active)
            }
            .navigationTitle(item == nil ? "New recurring" : "Edit recurring")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(name.isEmpty || amount <= 0) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let r = item {
                    name = r.name; amount = r.amount; direction = r.direction; category = r.category; frequency = r.frequency
                    nextDate = r.nextDate; isBill = r.isBill; autoCreate = r.autoCreate; remindDays = r.remindDaysBefore; active = r.active
                }
            }
            .onChange(of: direction) { _, d in
                if d == .income, !category.isIncome { category = .additionalIncome }
                if d == .expense, category.isIncome { category = .rent }
            }
        }
    }

    private func save() {
        let r = item ?? RecurringItem(name: name, amount: amount, direction: direction, category: category, frequency: frequency, nextDate: nextDate)
        r.name = name; r.amount = amount; r.direction = direction; r.category = category; r.frequency = frequency
        r.nextDate = Calendar.app.date(bySettingHour: 9, minute: 0, second: 0, of: nextDate) ?? nextDate
        r.isBill = direction == .expense && isBill; r.autoCreate = autoCreate; r.remindDaysBefore = remindDays; r.active = active
        if item == nil { context.insert(r) }
        AppCoordinator.afterChange(context)
        dismiss()
    }
}
