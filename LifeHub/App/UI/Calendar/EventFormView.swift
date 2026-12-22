import SwiftUI
import SwiftData

struct EventFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CalendarEvent.start) private var events: [CalendarEvent]

    let event: CalendarEvent?
    let defaultDate: Date?

    @State private var title = ""
    @State private var kind: EventKind = .other
    @State private var category: EventCategory = .personal
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var isAllDay = false
    @State private var recurrence: Recurrence = .none
    @State private var hasRecurrenceEnd = false
    @State private var recurrenceEnd = Date().addingTimeInterval(86400 * 90)
    @State private var location = ""
    @State private var notes = ""
    @State private var travelMinutes = 0
    @State private var reminders: Set<Int> = [15]
    @State private var customReminder = 30
    @State private var confirmDelete = false
    @State private var loaded = false

    private struct ReminderChoice: Identifiable { var minutes: Int; var label: String; var id: Int { minutes } }
    private let reminderChoices: [ReminderChoice] = [
        .init(minutes: 0, label: "At start"), .init(minutes: 15, label: "15 min before"), .init(minutes: 60, label: "1 hour before"),
        .init(minutes: 1440, label: "1 day before"), .init(minutes: 10080, label: "1 week before"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                    Picker("Type", selection: $kind) {
                        ForEach(EventKind.allCases.filter { $0 != .shift }) { Text($0.label).tag($0) }
                    }
                    .onChange(of: kind) { _, new in if event == nil { category = new.defaultCategory } }
                    Picker("Category", selection: $category) {
                        ForEach(EventCategory.allCases) { c in
                            Label(c.label, systemImage: "circle.fill").tint(c.color).tag(c)
                        }
                    }
                    if event?.shiftID != nil {
                        Label("Linked to a shift. Changing the time here moves the shift too.", systemImage: "link")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section {
                    Toggle("All day", isOn: $isAllDay)
                    DatePicker(kind == .assignment ? "Due" : "Starts", selection: $start,
                               displayedComponents: isAllDay ? .date : [.date, .hourAndMinute])
                        .onChange(of: start) { _, new in
                            // Never let the end fall before the start.
                            if end <= new { end = new.addingTimeInterval(3600) }
                        }
                    if kind != .assignment {
                        DatePicker("Ends", selection: $end, in: start..., displayedComponents: isAllDay ? .date : [.date, .hourAndMinute])
                    }
                    Picker("Repeat", selection: $recurrence) {
                        ForEach(Recurrence.allCases) { Text($0.label).tag($0) }
                    }
                    if recurrence != .none {
                        Toggle("End repeat", isOn: $hasRecurrenceEnd)
                        if hasRecurrenceEnd {
                            DatePicker("Until", selection: $recurrenceEnd, in: start..., displayedComponents: .date)
                        }
                    }
                }

                if !clashes.isEmpty {
                    Section {
                        ForEach(clashes) { c in
                            Label("Clashes with \(c.title) (\(c.start.formatted(date: .omitted, time: .shortened))–\(c.end.formatted(date: .omitted, time: .shortened)))",
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red).font(.subheadline)
                        }
                    } header: { Text("Conflicts") }
                }

                Section("Where") {
                    TextField("Location", text: $location)
                    MinutesStepper(title: "Travel time", minutes: $travelMinutes, step: 5, range: 0...180)
                    if travelMinutes > 0 && !isAllDay {
                        Text("You'll get a \"leave now\" alert at \(start.addingTimeInterval(-Double(travelMinutes + 5) * 60).formatted(date: .omitted, time: .shortened)).")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section("Reminders") {
                    ForEach(reminderChoices) { choice in
                        Toggle(choice.label, isOn: Binding(get: { reminders.contains(choice.minutes) },
                                                           set: { if $0 { reminders.insert(choice.minutes) } else { reminders.remove(choice.minutes) } }))
                    }
                    HStack {
                        Stepper("Custom: \(customReminder) min before", value: $customReminder, in: 5...600, step: 5)
                    }
                    Button("Add custom reminder") { reminders.insert(customReminder) }
                    let custom = reminders.subtracting(reminderChoices.map(\.minutes)).sorted()
                    ForEach(custom, id: \.self) { m in
                        HStack {
                            Text("\(m) min before")
                            Spacer()
                            Button(role: .destructive) { reminders.remove(m) } label: { Image(systemName: "minus.circle.fill") }
                        }
                    }
                }

                Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
                }

                if event != nil {
                    Section {
                        Button("Delete event", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(event == nil ? "New event" : "Edit event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || end < start)
                }
            }
            .confirmationDialog("Delete this event?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(event?.shiftID != nil ? "Delete event and shift" : "Delete", role: .destructive) {
                    if let event { ShiftSync.deleteEvent(event, in: context) }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
    }

    private var clashes: [Occurrence] {
        guard !isAllDay else { return [] }
        let cal = Calendar.app
        let day = cal.startOfDay(for: start)
        let occ = ScheduleExpander.occurrences(of: events, from: day, to: cal.date(byAdding: .day, value: 2, to: day)!)
        let effectiveEnd = kind == .assignment ? start.addingTimeInterval(60) : end
        return ConflictDetector.clashes(start: start, end: effectiveEnd, travelMinutes: travelMinutes,
                                        excluding: event?.id, in: occ)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let e = event {
            title = e.title; kind = e.kind; category = e.category; start = e.start; end = e.end
            isAllDay = e.isAllDay; recurrence = e.recurrence; location = e.location; notes = e.notes
            travelMinutes = e.travelMinutes; reminders = Set(e.reminderOffsets)
            if let r = e.recurrenceEnd { hasRecurrenceEnd = true; recurrenceEnd = r }
        } else {
            let cal = Calendar.app
            let base = defaultDate ?? .now
            let hour = cal.isDateInToday(base) ? cal.component(.hour, from: .now) + 1 : 9
            start = cal.date(bySettingHour: min(hour, 23), minute: 0, second: 0, of: base) ?? base
            end = start.addingTimeInterval(3600)
            travelMinutes = 0
        }
    }

    private func save() {
        let e = event ?? CalendarEvent(title: title, start: start, end: end, category: category, kind: kind)
        e.title = title.trimmingCharacters(in: .whitespaces)
        if e.shiftID == nil { e.kind = kind }
        e.category = category
        let cal = Calendar.app
        if isAllDay {
            e.start = cal.startOfDay(for: start)
            e.end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(end, start)))!.addingTimeInterval(-60)
        } else {
            e.start = start
            e.end = kind == .assignment ? start : end
        }
        e.isAllDay = isAllDay
        e.recurrence = recurrence
        e.recurrenceEnd = recurrence != .none && hasRecurrenceEnd ? cal.date(bySettingHour: 23, minute: 59, second: 0, of: recurrenceEnd) : nil
        e.location = location
        e.notes = notes
        e.travelMinutes = travelMinutes
        e.reminderOffsets = reminders.sorted()
        if event == nil { context.insert(e) }
        if e.shiftID != nil { ShiftSync.eventChanged(e, in: context) } else { AppCoordinator.afterChange(context) }
        dismiss()
    }
}
