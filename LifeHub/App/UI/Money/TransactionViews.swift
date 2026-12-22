import SwiftUI
import SwiftData

struct TransactionFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]

    let transaction: MoneyTransaction?
    let direction: Direction
    /// Filled in by Work → Record pay received.
    var prefill: (amount: Decimal, category: MoneyCategory, payee: String)? = nil

    @State private var kind: Direction = .expense
    @State private var amount: Decimal = 0
    @State private var category: MoneyCategory = .groceries
    @State private var payee = ""
    @State private var date = Date()
    @State private var notes = ""
    @State private var accountID: UUID?
    @State private var toAccountID: UUID?
    @State private var makeRecurring = false
    @State private var frequency: Frequency = .monthly
    @State private var loaded = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                if prefill != nil && transaction == nil {
                    Section {
                        Text("This is the estimated net pay. Change it to the amount that actually landed in your bank.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(Direction.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, new in
                        if new == .income, !category.isIncome { category = .woolworthsPay }
                        if new == .expense, category.isIncome { category = .groceries }
                    }
                    MoneyField(title: "Amount", value: $amount)
                    if kind != .transfer {
                        Picker("Category", selection: $category) {
                            ForEach(kind == .income ? MoneyCategory.incomeCases : MoneyCategory.expenseCases) {
                                Label($0.label, systemImage: $0.symbol).tag($0)
                            }
                        }
                    }
                    TextField(kind == .income ? "From" : "Payee", text: $payee)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                Section {
                    Picker(kind == .transfer ? "From account" : "Account", selection: $accountID) {
                        ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                    }
                    if kind == .transfer {
                        Picker("To account", selection: $toAccountID) {
                            ForEach(accounts.filter { $0.id != accountID }) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                }
                if transaction == nil && kind != .transfer {
                    Section {
                        Toggle("Repeats", isOn: $makeRecurring)
                        if makeRecurring {
                            Picker("Every", selection: $frequency) {
                                ForEach(Frequency.allCases) { Text($0.label).tag($0) }
                            }
                        }
                    } footer: {
                        if makeRecurring { Text("LifeHub adds it automatically on each due date and reminds you beforehand.") }
                    }
                }
                Section("Notes") { TextField("Notes", text: $notes, axis: .vertical) }
                if transaction != nil {
                    Section { Button("Delete", role: .destructive) { confirmDelete = true } }
                }
            }
            .navigationTitle(transaction == nil ? "New \(kind.label.lowercased())" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(amount <= 0 || (kind == .transfer && toAccountID == nil))
                }
            }
            .confirmationDialog("Delete this transaction?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let transaction { context.delete(transaction); AppCoordinator.afterChange(context) }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let t = transaction {
            kind = t.direction; amount = t.amount; category = t.category; payee = t.payee; date = t.date
            notes = t.notes; accountID = t.account?.id; toAccountID = t.transferToAccountID
        } else {
            kind = direction
            category = direction == .income ? .woolworthsPay : .groceries
            accountID = (accounts.first { $0.type == .everyday } ?? accounts.first)?.id
            if let p = prefill { amount = p.amount; category = p.category; payee = p.payee }
        }
    }

    private func save() {
        let account = accounts.first { $0.id == accountID }
        let t = transaction ?? MoneyTransaction(date: date, amount: amount, direction: kind, category: category, payee: payee, account: account)
        t.date = date
        t.amount = abs(amount)
        t.direction = kind
        t.category = kind == .transfer ? .transferIn : category
        t.payee = payee
        t.notes = notes
        t.account = account
        t.transferToAccountID = kind == .transfer ? toAccountID : nil
        if transaction == nil { context.insert(t) }

        // A transfer is two linked records: money out of one account, into the other. Neither counts as income or spending.
        if kind == .transfer, transaction == nil, let to = accounts.first(where: { $0.id == toAccountID }) {
            let incoming = MoneyTransaction(date: date, amount: amount, direction: .transfer, category: .transferIn,
                                            payee: payee.isEmpty ? "From \(account?.name ?? "account")" : payee, account: to)
            incoming.isTransferIn = true
            incoming.transferToAccountID = account?.id
            incoming.notes = notes
            context.insert(incoming)
            if payee.isEmpty { t.payee = "To \(to.name)" }
        }

        if makeRecurring, transaction == nil, kind != .transfer {
            let r = RecurringItem(name: payee.isEmpty ? category.label : payee, amount: amount, direction: kind,
                                  category: category, frequency: frequency, nextDate: frequency.next(after: date))
            r.accountID = accountID
            r.isBill = kind == .expense
            context.insert(r)
            t.recurringID = r.id
        }
        AppCoordinator.afterChange(context)
        if kind == .expense { NotificationService.shared.checkBudgets(context) }
        dismiss()
    }
}

struct TransactionsListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @State private var search = ""
    @State private var filter: MoneyCategory?
    @State private var direction: Direction?
    @State private var editing: MoneyTransaction?

    var body: some View {
        let filtered = transactions.filter { t in
            (search.isEmpty || t.payee.localizedCaseInsensitiveContains(search) || t.notes.localizedCaseInsensitiveContains(search))
                && (filter == nil || t.category == filter)
                && (direction == nil || t.direction == direction)
        }
        let grouped = Dictionary(grouping: filtered) { Calendar.app.dateInterval(of: .month, for: $0.date)!.start }
            .sorted { $0.key > $1.key }

        List {
            ForEach(grouped, id: \.key) { group in
                Section {
                    ForEach(group.value) { t in
                        Button { editing = t } label: { TransactionRow(transaction: t) }.buttonStyle(.plain)
                    }
                    .onDelete { idx in
                        for i in idx { context.delete(group.value[i]) }
                        AppCoordinator.afterChange(context)
                    }
                } header: {
                    let spent = group.value.filter { $0.direction == .expense }.reduce(Decimal(0)) { $0 + $1.amount }
                    let earned = group.value.filter { $0.direction == .income }.reduce(Decimal(0)) { $0 + $1.amount }
                    HStack {
                        Text(group.key.formatted(.dateTime.month(.wide).year()))
                        Spacer()
                        Text("+\(earned.audShort) / −\(spent.audShort)")
                    }
                }
            }
            if filtered.isEmpty {
                EmptyStateView(symbol: "magnifyingglass", title: "No transactions", message: "Nothing matches these filters.")
            }
        }
        .searchable(text: $search, prompt: "Search payee or notes")
        .navigationTitle("Transactions")
        .toolbar {
            Menu {
                Picker("Type", selection: $direction) {
                    Text("All types").tag(Direction?.none)
                    ForEach(Direction.allCases) { Text($0.label).tag(Optional($0)) }
                }
                Picker("Category", selection: $filter) {
                    Text("All categories").tag(MoneyCategory?.none)
                    ForEach(MoneyCategory.allCases) { Text($0.label).tag(Optional($0)) }
                }
            } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
        }
        .sheet(item: $editing) { TransactionFormView(transaction: $0, direction: $0.direction) }
    }
}

struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Query private var accounts: [Account]
    @State private var name = ""
    @State private var type: AccountType = .everyday
    @State private var opening: Decimal = 0

    var body: some View {
        Form {
            Section {
                ForEach(accounts) { a in
                    NavigationLink { AccountEditView(account: a) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(a.name)
                                Text(a.type.label).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(a.balance.aud).monospacedDigit()
                        }
                    }
                }
                .onDelete { idx in
                    for i in idx { context.delete(accounts[i]) }
                    AppCoordinator.afterChange(context)
                }
            } footer: {
                Text("Set each opening balance to what your bank app shows today. LifeHub adds and subtracts from there.")
            }
            Section("Add account") {
                TextField("Name", text: $name)
                Picker("Type", selection: $type) { ForEach(AccountType.allCases) { Text($0.label).tag($0) } }
                MoneyField(title: "Opening balance", value: $opening)
                Button("Add") {
                    context.insert(Account(name: name, type: type, openingBalance: opening))
                    name = ""; opening = 0
                    AppCoordinator.afterChange(context)
                }
                .disabled(name.isEmpty)
            }
        }
        .navigationTitle("Accounts")
    }
}

struct AccountEditView: View {
    @Environment(\.modelContext) private var context
    @Bindable var account: Account
    var body: some View {
        Form {
            TextField("Name", text: $account.name)
            Picker("Type", selection: Binding(get: { account.type }, set: { account.type = $0 })) {
                ForEach(AccountType.allCases) { Text($0.label).tag($0) }
            }
            MoneyField(title: "Opening balance", value: $account.openingBalance)
            DatePicker("Opening date", selection: $account.openingDate, displayedComponents: .date)
            LabeledContent("Current balance", value: account.balance.aud)
        }
        .navigationTitle(account.name)
        .onDisappear { AppCoordinator.afterChange(context) }
    }
}
