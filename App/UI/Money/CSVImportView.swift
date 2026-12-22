import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct CSVImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query private var transactions: [MoneyTransaction]

    @State private var pickFile = false
    @State private var rawRows: [[String]] = []
    @State private var mapping = CSVImporter.Mapping()
    @State private var rows: [CSVImporter.Row] = []
    @State private var skipped: [String] = []
    @State private var accountID: UUID?
    @State private var include: Set<Int> = []
    @State private var categoryOverrides: [Int: MoneyCategory] = [:]
    @State private var message: String?

    private let dateFormats = ["dd/MM/yyyy", "d/M/yyyy", "dd/MM/yy", "yyyy-MM-dd", "dd-MM-yyyy", "dd MMM yyyy", "d MMM yyyy", "MM/dd/yyyy"]

    var body: some View {
        Form {
            Section {
                Button { pickFile = true } label: { Label(rawRows.isEmpty ? "Choose CSV file" : "Choose a different file", systemImage: "doc.badge.plus") }
                Picker("Into account", selection: $accountID) {
                    ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                }
            } footer: {
                Text("Export a CSV from your bank's website or app (CommBank, NAB, ANZ, Westpac, ING, Up). It stays on your phone.")
            }

            if !rawRows.isEmpty {
                let columns = rawRows.map(\.count).max() ?? 0
                let sample = rawRows.first ?? []
                Section("Columns") {
                    Toggle("First row is a header", isOn: $mapping.hasHeader)
                    columnPicker("Date", selection: $mapping.dateColumn, count: columns, sample: sample)
                    columnPicker("Description", selection: $mapping.descriptionColumn, count: columns, sample: sample)
                    Toggle("Separate debit and credit columns", isOn: Binding(
                        get: { mapping.amountColumn == nil },
                        set: { sep in
                            if sep { mapping.amountColumn = nil; mapping.debitColumn = mapping.debitColumn ?? 1; mapping.creditColumn = mapping.creditColumn ?? 2 }
                            else { mapping.amountColumn = 1 }
                        }))
                    if mapping.amountColumn != nil {
                        columnPicker("Amount", selection: Binding(get: { mapping.amountColumn ?? 1 }, set: { mapping.amountColumn = $0 }), count: columns, sample: sample)
                    } else {
                        columnPicker("Debit (out)", selection: Binding(get: { mapping.debitColumn ?? 1 }, set: { mapping.debitColumn = $0 }), count: columns, sample: sample)
                        columnPicker("Credit (in)", selection: Binding(get: { mapping.creditColumn ?? 2 }, set: { mapping.creditColumn = $0 }), count: columns, sample: sample)
                    }
                    Picker("Date format", selection: $mapping.dateFormat) {
                        ForEach(dateFormats, id: \.self) { Text($0).tag($0) }
                    }
                }
                .onChange(of: mapping) { _, _ in reread() }

                Section {
                    ForEach(rows) { r in
                        HStack(alignment: .top) {
                            Toggle(isOn: Binding(get: { include.contains(r.id) }, set: { if $0 { include.insert(r.id) } else { include.remove(r.id) } })) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(r.description).font(.subheadline).lineLimit(2)
                                    HStack {
                                        Text(r.date.formatted(date: .abbreviated, time: .omitted))
                                        if r.isDuplicate { Pill(text: "Already imported", color: .orange) }
                                    }
                                    .font(.caption).foregroundStyle(.secondary)
                                    Picker("Category", selection: Binding(get: { categoryOverrides[r.id] ?? r.category },
                                                                          set: { categoryOverrides[r.id] = $0 })) {
                                        ForEach(r.amount > 0 ? MoneyCategory.incomeCases : MoneyCategory.expenseCases) { Text($0.label).tag($0) }
                                    }
                                    .pickerStyle(.menu).font(.caption).labelsHidden()
                                }
                            }
                            Text(r.amount.aud).font(.subheadline.monospacedDigit()).foregroundStyle(r.amount > 0 ? .green : .primary)
                        }
                    }
                } header: {
                    Text("\(rows.count) rows · \(include.count) selected")
                } footer: {
                    if !skipped.isEmpty { Text("Skipped \(skipped.count): " + skipped.prefix(5).joined(separator: "; ")) }
                }
            }
            if let message { Section { Text(message).foregroundStyle(.green) } }
        }
        .navigationTitle("Import CSV")
        .toolbar {
            Button("Import \(include.count)", action: importSelected).disabled(include.isEmpty)
        }
        .fileImporter(isPresented: $pickFile, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
            if case .success(let url) = result { load(url) }
        }
        .onAppear { if accountID == nil { accountID = (accounts.first { $0.type == .everyday } ?? accounts.first)?.id } }
    }

    private func columnPicker(_ title: String, selection: Binding<Int>, count: Int, sample: [String]) -> some View {
        Picker(title, selection: selection) {
            ForEach(0..<max(count, 1), id: \.self) { i in
                Text("Column \(i + 1)" + (sample.indices.contains(i) ? ": \(sample[i].prefix(18))" : "")).tag(i)
            }
        }
    }

    private func load(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            message = "Couldn't read that file."
            return
        }
        rawRows = CSVImporter.parse(text)
        mapping = CSVImporter.guessMapping(rawRows)
        reread()
        message = nil
    }

    private func reread() {
        let existing = Set(transactions.compactMap(\.importFingerprint))
        let r = CSVImporter.read(rawRows, mapping: mapping, existingFingerprints: existing)
        rows = r.rows
        skipped = r.skipped
        include = Set(r.rows.filter { !$0.isDuplicate }.map(\.id))
    }

    private func importSelected() {
        let account = accounts.first { $0.id == accountID }
        var n = 0
        for r in rows where include.contains(r.id) {
            let cat = categoryOverrides[r.id] ?? r.category
            let t = MoneyTransaction(date: r.date, amount: abs(r.amount), direction: r.amount > 0 ? .income : .expense,
                                     category: cat, payee: r.description, account: account)
            t.importFingerprint = r.fingerprint
            context.insert(t)
            n += 1
        }
        AppCoordinator.afterChange(context)
        NotificationService.shared.checkBudgets(context)
        message = "Imported \(n) transaction\(n == 1 ? "" : "s")."
        reread()
    }
}
