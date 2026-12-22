import SwiftUI
import SwiftData

struct ShiftFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query private var shifts: [Shift]
    @Query private var holidays: [PublicHoliday]
    @Query private var events: [CalendarEvent]

    let shift: Shift?
    let defaultDate: Date?
    var prefill: (start: Date, end: Date, breakMinutes: Int)? = nil

    @State private var employerID: UUID?
    @State private var day = Calendar.app.startOfDay(for: .now)
    @State private var startTime = Date()
    @State private var endTime = Date()
    @State private var breakMinutes = 30
    @State private var manualEarnings: Decimal = 0
    @State private var customBreakStart = false
    @State private var breakStart = Date()
    @State private var department = ""
    @State private var type: ShiftType = .regular
    @State private var notes = ""
    @State private var status: ShiftStatus = .scheduled
    @State private var actualStart = Date()
    @State private var actualEnd = Date()
    @State private var missedIn = false
    @State private var missedOut = false
    @State private var repeatWeeks = 0
    @State private var confirmDelete = false
    @State private var loaded = false

    private let cal = Calendar.app

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Employer", selection: $employerID) {
                        ForEach(employers) { Text($0.name).tag(Optional($0.id)) }
                    }
                    DatePicker("Date", selection: $day, displayedComponents: .date)
                    DatePicker("Start", selection: $startTime, displayedComponents: .hourAndMinute)
                    DatePicker("Finish", selection: $endTime, displayedComponents: .hourAndMinute)
                    if times.end <= times.start || !cal.isDate(times.end, inSameDayAs: times.start) {
                        Text("Finishes the next day").font(.footnote).foregroundStyle(.secondary)
                    }
                    if selectedEmployer?.entersEarnings == true {
                        MoneyField(title: status == .worked ? "Earned" : "Expected earnings", value: $manualEarnings)
                    } else {
                        MinutesStepper(title: "Unpaid break", minutes: $breakMinutes, step: 5, range: 0...120)
                    }
                    if breakMinutes > 0, selectedEmployer?.entersEarnings != true {
                        Toggle("Set break time", isOn: $customBreakStart)
                        if customBreakStart {
                            DatePicker("Break starts", selection: $breakStart, displayedComponents: .hourAndMinute)
                        }
                    }
                } footer: {
                    Text(selectedEmployer?.entersEarnings == true
                         ? "Type what you earned (for Uber, from your earnings statement). For a future shift, enter what you expect."
                         : "Without a set time, the break is taken from the middle of the shift.")
                }

                Section("Details") {
                    TextField("Department or location", text: $department)
                    Picker("Shift type", selection: $type) {
                        ForEach(ShiftType.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("Notes", text: $notes, axis: .vertical)
                    if shift == nil {
                        Stepper(repeatWeeks == 0 ? "Don't repeat" : "Repeat for \(repeatWeeks) more week\(repeatWeeks == 1 ? "" : "s")",
                                value: $repeatWeeks, in: 0...12)
                    }
                }

                Section("Status") {
                    Picker("Status", selection: $status) {
                        ForEach(ShiftStatus.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if status == .worked {
                        DatePicker("Actual start", selection: $actualStart)
                        DatePicker("Actual finish", selection: $actualEnd, in: actualStart...)
                        Toggle("Missed clock-in", isOn: $missedIn)
                        Toggle("Missed clock-out", isOn: $missedOut)
                        if missedIn || missedOut {
                            Text("Tell your manager so the missed punch is fixed before pay day.")
                                .font(.footnote).foregroundStyle(.orange)
                        }
                    }
                }

                if !clashes.isEmpty {
                    Section("Clashes") {
                        ForEach(clashes) { c in
                            Label("\(c.title), \(c.start.formatted(date: .omitted, time: .shortened))–\(c.end.formatted(date: .omitted, time: .shortened))",
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(c.kind == .exam || c.kind == .universityClass ? .red : .orange)
                                .font(.subheadline)
                        }
                    }
                }

                if let employer = selectedEmployer {
                    PayPreviewSection(preview: preview(employer), employer: employer)
                } else {
                    Section { Text("Add an employer in Settings to see pay.").foregroundStyle(.secondary) }
                }

                if shift != nil {
                    Section { Button("Delete shift", role: .destructive) { confirmDelete = true } }
                }
            }
            .navigationTitle(shift == nil ? "New shift" : "Edit shift")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(selectedEmployer == nil) }
            }
            .confirmationDialog("Delete this shift and its calendar event?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let shift { ShiftSync.delete(shift, in: context) }
                    dismiss()
                }
            }
            .onAppear(perform: load)
            .onChange(of: employerID) { _, _ in
                if shift == nil, department.isEmpty { department = selectedEmployer?.defaultDepartment ?? "" }
            }
            .onChange(of: startTime) { _, _ in autoBreak() }
            .onChange(of: endTime) { _, _ in autoBreak() }
        }
    }

    private var selectedEmployer: Employer? { employers.first { $0.id == employerID } }

    /// Combines the date with the two time pickers. A finish at or before the start is the next day.
    private var times: (start: Date, end: Date) {
        let s = combine(day, startTime)
        var e = combine(day, endTime)
        if e <= s { e = cal.date(byAdding: .day, value: 1, to: e)! }
        return (s, e)
    }

    private func combine(_ day: Date, _ time: Date) -> Date {
        let t = cal.dateComponents([.hour, .minute], from: time)
        return cal.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: 0, of: day) ?? day
    }

    private var clashes: [Occurrence] {
        let t = times
        let occ = ScheduleExpander.occurrences(of: events, from: cal.startOfDay(for: t.start), to: t.end.addingTimeInterval(86400))
        return ConflictDetector.clashes(start: t.start, end: t.end, travelMinutes: AppSettings.defaultTravelMinutes,
                                        excluding: shift?.eventID, in: occ)
            .filter { $0.shiftID != shift?.id }
    }

    struct Preview {
        var shiftPay: ShiftPay?
        var week: PayBreakdown
        var extraGross: Decimal
        var extraTax: Decimal
    }

    private func preview(_ employer: Employer) -> Preview {
        let t = times
        let others = shifts.filter { $0.id != shift?.id }
        let useActual = status == .worked
        let start = useActual ? actualStart : t.start
        let end = useActual ? actualEnd : t.end
        let q = PayService.quote(start: start, end: end, breakMinutes: employer.entersEarnings ? 0 : breakMinutes, employer: employer,
                                 existing: others, holidays: holidays.map(\.input), earnings: manualEarnings)
        return Preview(shiftPay: q.shift, week: q.week, extraGross: q.extraGross, extraTax: q.extraTax)
    }

    /// Suggests a 30 min unpaid break for shifts over 5 hours (until you change it yourself).
    private func autoBreak() {
        guard loaded, shift == nil, selectedEmployer?.entersEarnings != true else { return }
        let minutes = Int(times.end.timeIntervalSince(times.start) / 60)
        breakMinutes = minutes > 5 * 60 ? 30 : 0
    }

    private func load() {
        guard !loaded else { return }
        if let s = shift {
            employerID = s.employer?.id
            day = cal.startOfDay(for: s.start)
            startTime = s.start
            endTime = s.end
            breakMinutes = s.unpaidBreakMinutes
            manualEarnings = s.manualEarnings
            if let b = s.breakStart { customBreakStart = true; breakStart = b }
            department = s.department
            type = s.shiftType
            notes = s.notes
            status = s.status
            actualStart = s.actualStart ?? s.start
            actualEnd = s.actualEnd ?? s.end
            missedIn = s.missedClockIn
            missedOut = s.missedClockOut
        } else {
            let e = employers.first { $0.isWoolworths } ?? employers.first
            employerID = e?.id
            department = e?.defaultDepartment ?? ""
            day = cal.startOfDay(for: defaultDate ?? .now)
            startTime = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
            endTime = cal.date(bySettingHour: 17, minute: 0, second: 0, of: day)!
            breakMinutes = 30
            if let p = prefill {
                day = cal.startOfDay(for: p.start)
                startTime = p.start
                endTime = p.end
                breakMinutes = p.breakMinutes
            }
            actualStart = startTime
            actualEnd = endTime
        }
        DispatchQueue.main.async { loaded = true }
    }

    private func save() {
        guard let employer = selectedEmployer else { return }
        let t = times
        let target = shift ?? Shift(employer: employer, start: t.start, end: t.end)
        apply(to: target, employer: employer, start: t.start, end: t.end)
        ShiftSync.save(target, in: context)

        if shift == nil, repeatWeeks > 0 {
            for w in 1...repeatWeeks {
                let s = cal.date(byAdding: .day, value: 7 * w, to: t.start)!
                let e = cal.date(byAdding: .day, value: 7 * w, to: t.end)!
                let copy = Shift(employer: employer, start: s, end: e)
                apply(to: copy, employer: employer, start: s, end: e)
                copy.status = .scheduled
                copy.actualStart = nil
                copy.actualEnd = nil
                copy.breakStart = customBreakStart ? cal.date(byAdding: .day, value: 7 * w, to: combine(day, breakStart)) : nil
                ShiftSync.save(copy, in: context)
            }
        }
        dismiss()
    }

    private func apply(to s: Shift, employer: Employer, start: Date, end: Date) {
        s.employer = employer
        s.start = start
        s.end = end
        s.unpaidBreakMinutes = employer.entersEarnings ? 0 : breakMinutes
        s.manualEarnings = employer.entersEarnings ? manualEarnings : 0
        var b = customBreakStart && breakMinutes > 0 ? combine(day, breakStart) : nil
        if let bs = b, bs < start { b = cal.date(byAdding: .day, value: 1, to: bs) }
        s.breakStart = b
        s.department = department
        s.shiftType = type
        s.notes = notes
        s.status = status
        s.actualStart = status == .worked ? actualStart : nil
        s.actualEnd = status == .worked ? actualEnd : nil
        s.missedClockIn = status == .worked && missedIn
        s.missedClockOut = status == .worked && missedOut
    }
}

struct PayPreviewSection: View {
    var preview: ShiftFormView.Preview
    var employer: Employer

    var body: some View {
        Section {
            if let pay = preview.shiftPay {
                ForEach(pay.lines) { line in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(line.label).font(.subheadline)
                            Text(employer.entersEarnings ? "\(HoursFormat.string(minutes: line.minutes)) worked" : "\(HoursFormat.string(minutes: line.minutes)) at \(line.rate.roundedTo(2).aud)/hr")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(line.amount.aud).monospacedDigit()
                    }
                }
                HStack {
                    Text("This shift").font(.headline)
                    Spacer()
                    Text(pay.gross.aud).font(.headline.monospacedDigit())
                }
                HStack {
                    Text("Week goes up by").font(.subheadline)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(preview.extraGross.aud + " gross").font(.subheadline.monospacedDigit())
                        Text((preview.extraGross - preview.extraTax).aud + " after est. tax").font(.caption).foregroundStyle(.secondary)
                    }
                }
                DisclosureGroup("Rules applied") {
                    ForEach(preview.week.rulesApplied, id: \.self) { Text($0).font(.caption) }
                    ForEach(preview.week.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
                }
                .font(.subheadline)
            } else {
                Text("Set a start and finish to see pay.").foregroundStyle(.secondary)
            }
        } header: {
            Text(employer.entersEarnings ? "Earnings · \(employer.taxScale.shortLabel)" : "Estimated pay · \(employer.ruleSet.name)")
        } footer: {
            Text("Overtime and weekly limits are worked out with your other shifts that week.")
        }
    }
}
