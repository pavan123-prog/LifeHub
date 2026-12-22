import SwiftUI
import SwiftData
import Charts

struct EarningsHistoryView: View {
    enum Period: String, CaseIterable, Identifiable { case weekly = "Weekly", monthly = "Monthly"; var id: String { rawValue } }

    @Query private var shifts: [Shift]
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query private var holidays: [PublicHoliday]
    @Query(sort: \Payslip.payDate) private var payslips: [Payslip]
    @State private var period: Period = .weekly

    struct Bar: Identifiable {
        var start: Date
        var label: String
        var employer: String
        var gross: Double
        var id: String { "\(start.timeIntervalSince1970)-\(employer)" }
    }

    var body: some View {
        let cal = Calendar.app
        let holidayInputs = holidays.map(\.input)
        let bars = makeBars(cal: cal, holidays: holidayInputs)
        let total = bars.reduce(0) { $0 + $1.gross }
        let fyStart = FinancialYear.start(for: .now)
        let fyPayslips = payslips.filter { $0.payDate >= fyStart }

        List {
            Section {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Chart(bars) { b in
                    BarMark(x: .value("Period", b.label), y: .value("Gross", b.gross))
                        .foregroundStyle(by: .value("Employer", b.employer))
                        .cornerRadius(4)
                }
                .chartYAxis { AxisMarks(format: .currency(code: "AUD").precision(.fractionLength(0))) }
                .frame(height: 220)
                Text("\(period == .weekly ? "Last 12 weeks" : "Last 12 months"): \(Decimal(total).audShort) estimated gross")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section(FinancialYear.label(for: .now) + " from payslips") {
                LabeledContent("Gross", value: fyPayslips.reduce(Decimal(0)) { $0 + $1.gross }.aud)
                LabeledContent("Tax withheld", value: fyPayslips.reduce(Decimal(0)) { $0 + $1.tax }.aud)
                LabeledContent("Net", value: fyPayslips.reduce(Decimal(0)) { $0 + $1.net }.aud)
                LabeledContent("Super", value: fyPayslips.reduce(Decimal(0)) { $0 + $1.superAmount }.aud)
                Text("Tax withheld is not tax owed. Your tax return works out the real amount.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("By \(period == .weekly ? "week" : "month")") {
                let grouped = Dictionary(grouping: bars, by: \.start).sorted { $0.key > $1.key }
                ForEach(grouped, id: \.key) { group in
                    HStack {
                        Text(group.value.first?.label ?? "")
                        Spacer()
                        Text(Decimal(group.value.reduce(0) { $0 + $1.gross }).roundedTo(2).aud).monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle("Earnings")
    }

    private func makeBars(cal: Calendar, holidays: [HolidayInput]) -> [Bar] {
        var out: [Bar] = []
        let f = DateFormatter()
        f.dateFormat = period == .weekly ? "d/M" : "MMM"
        for back in (0..<12).reversed() {
            let start: Date
            let end: Date
            if period == .weekly {
                start = cal.date(byAdding: .day, value: -7 * back, to: cal.startOfWeek(for: .now))!
                end = cal.date(byAdding: .day, value: 7, to: start)!
            } else {
                let m = cal.dateInterval(of: .month, for: .now)!.start
                start = cal.date(byAdding: .month, value: -back, to: m)!
                end = cal.date(byAdding: .month, value: 1, to: start)!
            }
            for e in employers {
                let est = PayService.estimate(employer: e, shifts: shifts, from: start, to: end, holidays: holidays, calendar: cal)
                if est.gross > 0 || e.isWoolworths {
                    out.append(Bar(start: start, label: f.string(from: start), employer: e.name, gross: est.gross.asDouble))
                }
            }
        }
        return out
    }
}
