import SwiftUI
import SwiftData

/// "Should I take this shift?" — prices a shift and checks clashes without saving anything.
struct PayCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var router: Router
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query private var shifts: [Shift]
    @Query private var holidays: [PublicHoliday]
    @Query private var events: [CalendarEvent]

    @State private var employerID: UUID?
    @State private var start = Calendar.app.date(bySettingHour: 9, minute: 0, second: 0, of: .now.addingTimeInterval(86400))!
    @State private var hours: Double = 6
    @State private var breakMinutes = 30
    @State private var expected: Decimal = 0

    private var employer: Employer? { employers.first { $0.id == employerID } ?? employers.first }
    private var end: Date { start.addingTimeInterval(hours * 3600) }

    var body: some View {
        NavigationStack {
            Form {
                Section("The offer") {
                    Picker("Employer", selection: $employerID) {
                        ForEach(employers) { Text($0.name).tag(Optional($0.id)) }
                    }
                    DatePicker("Starts", selection: $start)
                    Stepper("Length: \(hours.formatted(.number.precision(.fractionLength(0...1)))) hrs", value: $hours, in: 1...12, step: 0.5)
                    if employer?.entersEarnings == true {
                        MoneyField(title: "Expected earnings", value: $expected)
                    } else {
                        MinutesStepper(title: "Unpaid break", minutes: $breakMinutes, step: 5, range: 0...90)
                    }
                    Text("Finishes \(end.formatted(date: .omitted, time: .shortened))").foregroundStyle(.secondary)
                }

                if let employer {
                    let q = PayService.quote(start: start, end: end, breakMinutes: employer.entersEarnings ? 0 : breakMinutes, employer: employer,
                                             existing: shifts, holidays: holidays.map(\.input), earnings: expected)
                    Section("What you'd earn") {
                        HStack {
                            StatTile(label: "Gross", value: q.extraGross.aud)
                            StatTile(label: "After est. tax", value: q.extraNet.aud, tint: .green)
                        }
                        if let pay = q.shift {
                            ForEach(pay.lines) { l in
                                HStack {
                                    Text(l.label).font(.subheadline)
                                    Spacer()
                                    Text("\(HoursFormat.string(minutes: l.minutes)) · \(l.amount.aud)").font(.subheadline.monospacedDigit())
                                }
                            }
                            let effective = pay.paidMinutes > 0 ? q.extraNet / Decimal(minutes: pay.paidMinutes) : 0
                            Text("That's \(effective.roundedTo(2).aud) an hour take-home.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    let occ = ScheduleExpander.occurrences(of: events, from: Calendar.app.startOfDay(for: start), to: end.addingTimeInterval(86400))
                    let clashes = ConflictDetector.clashes(start: start, end: end, travelMinutes: AppSettings.defaultTravelMinutes, excluding: nil, in: occ)
                    Section("Your calendar") {
                        if clashes.isEmpty {
                            Label("No clashes", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            ForEach(clashes) { c in
                                Label("\(c.title) \(c.start.formatted(date: .omitted, time: .shortened))–\(c.end.formatted(date: .omitted, time: .shortened))",
                                      systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Should I take it?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add shift") {
                        router.sheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { router.sheet = .prefilledShift(start: start, end: end, breakMinutes: breakMinutes) }
                    }
                }
            }
            .onAppear { if employerID == nil { employerID = (employers.first { $0.isWoolworths } ?? employers.first)?.id } }
        }
    }
}
