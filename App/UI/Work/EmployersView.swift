import SwiftUI
import SwiftData

struct EmployersView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @State private var adding = false

    var body: some View {
        List {
            ForEach(employers) { e in
                NavigationLink { EmployerEditView(employer: e) } label: {
                    HStack {
                        CategoryDot(color: e.category.color)
                        VStack(alignment: .leading) {
                            Text(e.name).font(.subheadline.weight(.semibold))
                            Text(e.entersEarnings ? "You enter what you earn · \(e.taxScale.shortLabel)"
                                 : "\(e.employmentType.label) · \(e.baseRate.aud)/hr base · \(e.ruleSet.name)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { idx in
                for i in idx { context.delete(employers[i]) }
                AppCoordinator.afterChange(context)
            }
            Section {
                Button { adding = true } label: { Label("Add employer", systemImage: "plus") }
                Button {
                    let uber = Employer(name: "Uber", isWoolworths: false, type: .casual, classification: "Delivery partner",
                                        baseRate: 0, ruleSet: PayRulePresets.flatRate, taxScale: .noWithholding,
                                        payCycle: .weekly, category: .otherWork)
                    uber.entersEarnings = true
                    uber.superRate = 0
                    uber.payWeekday = 3
                    context.insert(uber)
                    AppCoordinator.afterChange(context)
                } label: { Label("Add Uber (enter earnings yourself)", systemImage: "car.fill") }
                    .disabled(employers.contains { $0.name.lowercased() == "uber" })
            } footer: {
                Text("Deleting an employer deletes its shifts.")
            }
        }
        .navigationTitle("Employers")
        .sheet(isPresented: $adding) {
            NavigationStack { EmployerEditView(employer: nil) }
        }
    }
}

struct EmployerEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let employer: Employer?

    @State private var name = ""
    @State private var isWoolworths = false
    @State private var entersEarnings = false
    @State private var type: EmploymentType = .casual
    @State private var classification = ""
    @State private var baseRate: Decimal = 0
    @State private var rules = PayRulePresets.generalRetailAward
    @State private var taxScale: TaxScale = .noTaxFreeThreshold
    @State private var payCycle: PayCycle = .weekly
    @State private var payWeekday = 4
    @State private var superRate: Decimal = 12
    @State private var department = ""
    @State private var category: EventCategory = .otherWork
    @State private var loaded = false
    @State private var confirmPreset: PayRuleSet?

    var body: some View {
        Form {
            Section("Job") {
                TextField("Employer name", text: $name)
                Picker("How you're paid", selection: $entersEarnings) {
                    Text("Hourly rate").tag(false)
                    Text("I enter what I earn").tag(true)
                }
                if entersEarnings {
                    Text("For Uber, gig or cash work. You type what you earned for each shift; no super is added.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Toggle("This is Woolworths", isOn: $isWoolworths)
                    Picker("Employment", selection: $type) {
                        ForEach(EmploymentType.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("Classification / level", text: $classification)
                    MoneyField(title: "Base hourly rate", value: $baseRate)
                }
                if type == .casual && !entersEarnings {
                    Text("Enter the base rate before casual loading. With loading: \((baseRate * (100 + rules.casualLoadingPercent) / 100).roundedTo(2).aud)/hr.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                TextField("Default department", text: $department)
                Picker("Calendar colour", selection: $category) {
                    ForEach([EventCategory.woolworths, .otherWork, .personal]) { Text($0.label).tag($0) }
                }
            }

            Section {
                Picker("Tax", selection: $taxScale) {
                    ForEach(TaxScale.allCases) { Text($0.label).tag($0) }
                }
                Picker("Pay cycle", selection: $payCycle) {
                    ForEach(PayCycle.allCases) { Text($0.label).tag($0) }
                }
                Picker("Pay day", selection: $payWeekday) {
                    ForEach(1...7, id: \.self) { Text(Calendar.app.weekdaySymbols[$0 - 1]).tag($0) }
                }
                if !entersEarnings { HStack {
                    Text("Super rate")
                    Spacer()
                    TextField("12", value: $superRate, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 60)
                    Text("%")
                } }
            } header: { Text("Tax and super") } footer: {
                Text("Only one employer should use the tax-free threshold. Usually that's your main job; your second job uses Scale 1.")
            }

            if !entersEarnings { Section {
                LabeledContent("Rules", value: rules.name)
                Text(rules.instrument).font(.caption).foregroundStyle(.secondary)
                Menu("Load a preset") {
                    ForEach(PayRulePresets.all) { p in Button(p.name) { confirmPreset = p } }
                }
                NavigationLink("Edit pay rules") { RuleSetEditor(rules: $rules, type: type, baseRate: baseRate) }
            } header: { Text("Award or agreement") } footer: {
                Text(rules.notes)
            } }
        }
        .navigationTitle(employer == nil ? "New employer" : name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if employer == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(name.isEmpty || (!entersEarnings && baseRate <= 0))
            }
        }
        .confirmationDialog("Replace the current pay rules with \(confirmPreset?.name ?? "")?",
                            isPresented: Binding(get: { confirmPreset != nil }, set: { if !$0 { confirmPreset = nil } }),
                            titleVisibility: .visible) {
            Button("Replace rules") { if let p = confirmPreset { rules = p }; confirmPreset = nil }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let e = employer else { return }
        name = e.name; isWoolworths = e.isWoolworths; entersEarnings = e.entersEarnings; type = e.employmentType; classification = e.classification
        baseRate = e.baseRate; rules = e.ruleSet; taxScale = e.taxScale; payCycle = e.payCycle; payWeekday = e.payWeekday
        superRate = e.superRate; department = e.defaultDepartment; category = e.category
    }

    private func save() {
        let e = employer ?? Employer(name: name, isWoolworths: isWoolworths, type: type, classification: classification,
                                     baseRate: baseRate, ruleSet: rules, taxScale: taxScale, payCycle: payCycle, category: category)
        e.name = name; e.isWoolworths = isWoolworths && !entersEarnings; e.entersEarnings = entersEarnings
        if entersEarnings { e.superRate = 0 }
        e.employmentType = type; e.classification = classification
        e.baseRate = baseRate; e.ruleSet = rules; e.taxScale = taxScale; e.payCycle = payCycle; e.payWeekday = payWeekday
        e.superRate = entersEarnings ? 0 : superRate; e.defaultDepartment = department; e.category = category
        if employer == nil { context.insert(e) }
        // Recolour this employer's shift events.
        for s in e.shifts ?? [] { ShiftSync.save(s, in: context) }
        AppCoordinator.afterChange(context)
        dismiss()
    }
}

struct RuleSetEditor: View {
    @Binding var rules: PayRuleSet
    var type: EmploymentType
    var baseRate: Decimal

    var body: some View {
        Form {
            Section("Name") {
                TextField("Rule set name", text: $rules.name)
                TextField("Award or agreement", text: $rules.instrument)
            }
            Section {
                ForEach($rules.bands) { $band in
                    NavigationLink { BandEditor(band: $band) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(band.name).font(.subheadline.weight(.semibold))
                            Text("\(dayText(band.weekdays)) \(clock(band.startMinute))–\(clock(band.endMinute)) · \(pct(band.permanentPercent)) / \(pct(band.casualPercent)) casual")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { rules.bands.remove(atOffsets: $0) }
                Button {
                    rules.bands.append(PenaltyBand(name: "New band", weekdays: [2, 3, 4, 5, 6], start: 18 * 60, end: 24 * 60,
                                                   permanent: 125, casual: 150, priority: 2))
                } label: { Label("Add time band", systemImage: "plus") }
            } header: { Text("Time bands") } footer: {
                Text("Percent of the base rate. Casual percentages include the casual loading. Where bands overlap, the higher priority wins.")
            }
            Section("Ordinary and public holidays") {
                PercentField(title: "Ordinary (permanent)", value: $rules.ordinaryPermanentPercent)
                PercentField(title: "Ordinary (casual)", value: $rules.ordinaryCasualPercent)
                PercentField(title: "Public holiday (permanent)", value: $rules.publicHolidayPermanentPercent)
                PercentField(title: "Public holiday (casual)", value: $rules.publicHolidayCasualPercent)
                PercentField(title: "Casual loading", value: $rules.casualLoadingPercent)
            }
            Section("Overtime") {
                Toggle("Overtime applies", isOn: $rules.overtime.enabled)
                OptionalHoursField(title: "After hours per day", value: $rules.overtime.dailyThresholdHours)
                OptionalHoursField(title: "After hours per week", value: $rules.overtime.weeklyThresholdHours)
                HoursField(title: "First tier length", value: $rules.overtime.firstTierHours)
                PercentField(title: "Mon–Sat first tier (perm.)", value: $rules.overtime.monSatFirstPermanent)
                PercentField(title: "Mon–Sat first tier (casual)", value: $rules.overtime.monSatFirstCasual)
                PercentField(title: "Mon–Sat after (perm.)", value: $rules.overtime.monSatAfterPermanent)
                PercentField(title: "Mon–Sat after (casual)", value: $rules.overtime.monSatAfterCasual)
                PercentField(title: "Sunday (perm.)", value: $rules.overtime.sundayPermanent)
                PercentField(title: "Sunday (casual)", value: $rules.overtime.sundayCasual)
                PercentField(title: "Public holiday (perm.)", value: $rules.overtime.publicHolidayPermanent)
                PercentField(title: "Public holiday (casual)", value: $rules.overtime.publicHolidayCasual)
            }
            Section("Minimum engagement") {
                HoursField(title: "Casual", value: $rules.minimumEngagementCasualHours)
                HoursField(title: "Part-time", value: $rules.minimumEngagementPartTimeHours)
            }
            Section("Notes") { TextField("Notes", text: $rules.notes, axis: .vertical) }
        }
        .navigationTitle("Pay rules")
    }

    func dayText(_ days: Set<Int>) -> String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        if days == [2, 3, 4, 5, 6] { return "Mon–Fri" }
        if days == [2, 3, 4, 5, 6, 7] { return "Mon–Sat" }
        return days.sorted().map { names[$0 - 1] }.joined(separator: ", ")
    }
    func clock(_ m: Int) -> String { m >= 1440 ? "midnight" : String(format: "%02d:%02d", m / 60, m % 60) }
    func pct(_ d: Decimal) -> String { "\(NSDecimalNumber(decimal: d).stringValue)%" }
}

struct BandEditor: View {
    @Binding var band: PenaltyBand
    private let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    var body: some View {
        Form {
            TextField("Name", text: $band.name)
            Section("Days") {
                ForEach(1...7, id: \.self) { d in
                    Toggle(names[d - 1], isOn: Binding(get: { band.weekdays.contains(d) },
                                                       set: { if $0 { band.weekdays.insert(d) } else { band.weekdays.remove(d) } }))
                }
            }
            Section("Time") {
                Stepper("From \(clock(band.startMinute))", value: $band.startMinute, in: 0...1425, step: 15)
                Stepper("Until \(clock(band.endMinute))", value: $band.endMinute, in: 15...1440, step: 15)
            }
            Section("Rates") {
                PercentField(title: "Permanent", value: $band.permanentPercent)
                PercentField(title: "Casual", value: $band.casualPercent)
                Stepper("Priority \(band.priority)", value: $band.priority, in: 0...9)
            }
            Section {
                OptionalHoursField(title: "Higher rate after", value: $band.escalateAfterHours)
                if band.escalateAfterHours != nil {
                    PercentField(title: "Then permanent", value: Binding(get: { band.escalatedPermanentPercent ?? band.permanentPercent },
                                                                          set: { band.escalatedPermanentPercent = $0 }))
                    PercentField(title: "Then casual", value: Binding(get: { band.escalatedCasualPercent ?? band.casualPercent },
                                                                       set: { band.escalatedCasualPercent = $0 }))
                    TextField("Shared counter group", text: $band.group)
                }
            } header: { Text("Escalation") } footer: {
                Text("For rules like \"first 3 hours at 150%, then 200%\". Bands with the same group share the hour count.")
            }
        }
        .navigationTitle(band.name)
    }

    func clock(_ m: Int) -> String { m >= 1440 ? "midnight" : String(format: "%02d:%02d", m / 60, m % 60) }
}

struct PercentField: View {
    var title: String
    @Binding var value: Decimal
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("100", value: $value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 70)
            Text("%").foregroundStyle(.secondary)
        }
    }
}

struct HoursField: View {
    var title: String
    @Binding var value: Decimal
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: $value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 60)
            Text("hrs").foregroundStyle(.secondary)
        }
    }
}

struct OptionalHoursField: View {
    var title: String
    @Binding var value: Decimal?
    var body: some View {
        Toggle(isOn: Binding(get: { value != nil }, set: { value = $0 ? (value ?? 3) : nil })) {
            HStack {
                Text(title)
                if let v = value {
                    Spacer()
                    TextField("0", value: Binding(get: { v }, set: { value = $0 }), format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 50)
                    Text("hrs").foregroundStyle(.secondary)
                }
            }
        }
    }
}
