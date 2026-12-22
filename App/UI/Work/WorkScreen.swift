import SwiftUI
import SwiftData
import UIKit

struct WorkScreen: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var router: Router
    @Query(sort: \Shift.start) private var shifts: [Shift]
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query private var holidays: [PublicHoliday]
    @State private var weekStart = Calendar.app.startOfWeek(for: .now)
    @State private var editing: Shift?
    @State private var exportURL: URL?

    private let cal = Calendar.app

    var body: some View {
        NavigationStack {
            let holidayInputs = holidays.map(\.input)
            let summary = PayService.weekSummary(employers: employers, shifts: shifts, weekContaining: weekStart, holidays: holidayInputs)
            let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
            let weekShifts = shifts.filter { $0.start >= weekStart && $0.start < weekEnd }

            List {
                Section {
                    WeekSummaryCard(summary: summary)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    if weekShifts.isEmpty {
                        Button { router.sheet = .newShift(weekStart) } label: { Label("No shifts this week. Add one", systemImage: "plus") }
                    }
                    ForEach(weekShifts) { s in
                        Button { editing = s } label: {
                            ShiftRow(shift: s, pay: summary.pays.first { $0.employerID == s.employer?.id }?.breakdown.pay(for: s.id))
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading) {
                            if s.status == .scheduled {
                                Button {
                                    s.status = .worked
                                    if s.actualStart == nil { s.actualStart = s.start; s.actualEnd = s.end }
                                    ShiftSync.save(s, in: context)
                                } label: { Label("Worked", systemImage: "checkmark") }.tint(.green)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { ShiftSync.delete(s, in: context) } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                } header: { Text("Shifts") }

                ForEach(summary.pays) { pay in
                    Section {
                        ForEach(pay.breakdown.lines) { line in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(line.label).font(.subheadline)
                                    Text(line.rate == 0 ? "\(HoursFormat.string(minutes: line.minutes)) worked"
                                         : "\(HoursFormat.decimal(line.hours.roundedTo(2))) × \(line.rate.roundedTo(2).aud) (\(NSDecimalNumber(decimal: line.percent).stringValue)%)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(line.amount.aud).font(.subheadline.monospacedDigit())
                            }
                        }
                        HStack {
                            Text("Net after est. tax").font(.subheadline)
                            Spacer()
                            Text(pay.net.aud).font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                        Button {
                            let e = employers.first { $0.id == pay.employerID }
                            router.sheet = .recordPay(amount: pay.net, category: e?.isWoolworths == true ? .woolworthsPay : .otherWorkPay,
                                                      payee: pay.employerName)
                        } label: {
                            Label("Record pay received", systemImage: "arrow.down.circle.fill")
                        }
                        DisclosureGroup("Rules applied") {
                            ForEach(pay.breakdown.rulesApplied, id: \.self) { Text($0).font(.caption) }
                            if employers.first(where: { $0.id == pay.employerID })?.entersEarnings != true {
                                Text("Tax: ATO \(pay.taxScale.shortLabel), \(TaxEstimator.financialYear) weekly formula. Super: \(NSDecimalNumber(decimal: employers.first { $0.id == pay.employerID }?.superRate ?? 12).stringValue)% of ordinary-time earnings.")
                                    .font(.caption)
                            }
                            ForEach(pay.breakdown.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
                        }
                        .font(.subheadline)
                    } header: {
                        Text("\(pay.employerName) breakdown")
                    } footer: {
                        Text("Estimates only. Your payslip is what you're actually paid.")
                    }
                }

                Section {
                    NavigationLink { PayslipsView() } label: { Label("Payslips & pay check", systemImage: "doc.text.magnifyingglass") }
                    NavigationLink { EarningsHistoryView() } label: { Label("Earnings history", systemImage: "chart.bar.xaxis") }
                    Button { router.sheet = .payCheck } label: { Label("Should I take this shift?", systemImage: "questionmark.circle") }
                    Button { exportURL = WeekExporter.csv(summary: summary, shifts: weekShifts) } label: {
                        Label("Export this week (CSV)", systemImage: "square.and.arrow.up")
                    }
                    NavigationLink { EmployersView() } label: { Label("Employers & pay rules", systemImage: "slider.horizontal.3") }
                    NavigationLink { EmployerEditView(employer: nil) } label: { Label("Add an employer (e.g. Uber)", systemImage: "person.badge.plus") }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Work")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack {
                        Button { weekStart = cal.date(byAdding: .day, value: -7, to: weekStart)! } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Previous week")
                        Text(weekLabel).font(.subheadline.weight(.semibold))
                        Button { weekStart = cal.date(byAdding: .day, value: 7, to: weekStart)! } label: { Image(systemName: "chevron.right") }
                            .accessibilityLabel("Next week")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { router.sheet = .newShift(weekStart > .now ? weekStart : nil) } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                        .accessibilityLabel("Add shift")
                }
            }
            .sheet(item: $editing) { ShiftFormView(shift: $0, defaultDate: nil) }
            .sheet(item: Binding(get: { exportURL.map { IdentifiedURL(url: $0) } }, set: { exportURL = $0?.url })) { ShareSheet(items: [$0.url]) }
        }
    }

    private var weekLabel: String {
        let end = cal.date(byAdding: .day, value: 6, to: weekStart)!
        if cal.isDate(weekStart, equalTo: .now, toGranularity: .weekOfYear) { return "This week" }
        return "\(weekStart.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated)))"
    }
}

struct WeekSummaryCard: View {
    var summary: WeekSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text("Estimated gross").font(.caption).foregroundStyle(.secondary)
                    Text(summary.gross.aud).font(.largeTitle.bold()).contentTransition(.numericText())
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("Hours").font(.caption).foregroundStyle(.secondary)
                    Text(HoursFormat.string(minutes: summary.paidMinutes)).font(.title2.weight(.semibold))
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    StatTile(label: "Weekday", value: HoursFormat.string(minutes: summary.weekdayMinutes))
                    StatTile(label: "Saturday", value: HoursFormat.string(minutes: summary.saturdayMinutes))
                    StatTile(label: "Sunday", value: HoursFormat.string(minutes: summary.sundayMinutes))
                    StatTile(label: "Pub. hol.", value: HoursFormat.string(minutes: summary.publicHolidayMinutes))
                }
            }
            Divider()
            HStack {
                StatTile(label: "Est. tax", value: summary.tax.aud, tint: .red)
                StatTile(label: "Est. net", value: summary.net.aud, tint: .green)
                StatTile(label: "Super (12%)", value: summary.superAmount.aud, tint: .blue)
            }
            if summary.overtimeMinutes > 0 {
                Label("\(HoursFormat.string(minutes: summary.overtimeMinutes)) paid at overtime rates", systemImage: "bolt.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .card()
    }
}

struct ShiftRow: View {
    var shift: Shift
    var pay: ShiftPay?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack {
                Text(shift.start.formatted(.dateTime.weekday(.abbreviated))).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(shift.start.formatted(.dateTime.day())).font(.title3.weight(.semibold))
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(shift.start.formatted(date: .omitted, time: .shortened)) – \(shift.end.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline.weight(.semibold))
                Text([shift.employer?.name, shift.department.isEmpty ? nil : shift.department,
                      shift.unpaidBreakMinutes > 0 ? "\(shift.unpaidBreakMinutes) min break" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    Pill(text: shift.status.label, color: shift.status == .worked ? .green : shift.status == .cancelled ? .gray : .blue)
                    if let actual = shift.actualMinutes, shift.status == .worked, actual != shift.rosteredMinutes {
                        let diff = actual - shift.rosteredMinutes
                        Pill(text: "\(diff > 0 ? "+" : "−")\(HoursFormat.string(minutes: abs(diff))) vs roster", color: diff > 0 ? .green : .orange)
                    }
                    if shift.missedClockIn || shift.missedClockOut { Pill(text: "Missed clock", color: .red) }
                }
            }
            Spacer()
            if let pay {
                VStack(alignment: .trailing) {
                    Text(pay.gross.aud).font(.subheadline.weight(.semibold).monospacedDigit())
                    Text(HoursFormat.string(minutes: pay.paidMinutes)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct IdentifiedURL: Identifiable {
    var url: URL
    var id: String { url.absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

enum WeekExporter {
    static func csv(summary: WeekSummary, shifts: [Shift]) -> URL? {
        var lines = ["Date,Employer,Start,Finish,Break (min),Department,Status,Paid hours,Estimated gross"]
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let tf = DateFormatter(); tf.dateFormat = "HH:mm"
        func q(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        for s in shifts {
            let pay = summary.pays.first { $0.employerID == s.employer?.id }?.breakdown.pay(for: s.id)
            lines.append([df.string(from: s.start), q(s.employer?.name ?? ""), tf.string(from: s.payStart), tf.string(from: s.payEnd),
                          "\(s.unpaidBreakMinutes)", q(s.department), s.status.label,
                          "\(Decimal(minutes: pay?.paidMinutes ?? 0).roundedTo(2))", "\(pay?.gross ?? 0)"].joined(separator: ","))
        }
        lines.append("")
        lines.append("Pay line,Hours,Rate,Amount")
        for p in summary.pays {
            for l in p.breakdown.lines {
                lines.append([q("\(p.employerName): \(l.label)"), "\(l.hours.roundedTo(2))", "\(l.rate.roundedTo(2))", "\(l.amount)"].joined(separator: ","))
            }
        }
        lines.append("")
        lines.append("Total gross,,,\(summary.gross)")
        lines.append("Estimated tax,,,\(summary.tax)")
        lines.append("Estimated net,,,\(summary.net)")
        lines.append("Super,,,\(summary.superAmount)")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LifeHub week \(df.string(from: summary.weekStart)).csv")
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
