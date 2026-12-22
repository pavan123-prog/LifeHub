import SwiftUI
import SwiftData
import EventKit

struct CalendarImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var bridge = CalendarBridge.shared

    @State private var selectedCalendars: Set<String> = []
    @State private var from = Calendar.app.startOfDay(for: .now)
    @State private var to = Calendar.app.date(byAdding: .month, value: 3, to: .now)!
    @State private var candidates: [CalendarBridge.ImportCandidate] = []
    @State private var chosen: Set<String> = []
    @State private var categories: [String: EventCategory] = [:]
    @State private var result: String?

    var body: some View {
        NavigationStack {
            Form {
                if !bridge.authorized {
                    Section {
                        Text("LifeHub needs access to your calendars to import events.")
                        Button("Allow calendar access") { Task { _ = await bridge.requestAccess() } }
                    }
                } else {
                    Section("Calendars") {
                        ForEach(bridge.calendars.filter { $0.calendarIdentifier != AppSettings.appleCalendarID }, id: \.calendarIdentifier) { cal in
                            Toggle(isOn: Binding(get: { selectedCalendars.contains(cal.calendarIdentifier) },
                                                 set: { if $0 { selectedCalendars.insert(cal.calendarIdentifier) } else { selectedCalendars.remove(cal.calendarIdentifier) } })) {
                                HStack {
                                    Circle().fill(Color(cgColor: cal.cgColor)).frame(width: 10, height: 10)
                                    Text(cal.title)
                                }
                            }
                        }
                    }
                    Section("Dates") {
                        DatePicker("From", selection: $from, displayedComponents: .date)
                        DatePicker("To", selection: $to, in: from..., displayedComponents: .date)
                        Button("Find events") { load() }.disabled(selectedCalendars.isEmpty)
                    }
                    if !candidates.isEmpty {
                        Section {
                            ForEach(candidates) { c in
                                VStack(alignment: .leading, spacing: 6) {
                                    Toggle(isOn: Binding(get: { chosen.contains(c.id) },
                                                         set: { if $0 { chosen.insert(c.id) } else { chosen.remove(c.id) } })) {
                                        VStack(alignment: .leading) {
                                            Text(c.title).font(.subheadline.weight(.semibold))
                                            Text(c.start.formatted(date: .abbreviated, time: c.isAllDay ? .omitted : .shortened) + " · " + c.calendarTitle)
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Picker("Category", selection: Binding(get: { categories[c.id] ?? c.suggested },
                                                                          set: { categories[c.id] = $0 })) {
                                        ForEach(EventCategory.allCases) { Text($0.label).tag($0) }
                                    }
                                    .pickerStyle(.menu)
                                    .font(.caption)
                                }
                            }
                        } header: {
                            HStack {
                                Text("\(candidates.count) events")
                                Spacer()
                                Button(chosen.count == candidates.count ? "None" : "All") {
                                    chosen = chosen.count == candidates.count ? [] : Set(candidates.map(\.id))
                                }
                            }
                        }
                    }
                    if let result { Section { Text(result).foregroundStyle(.green) } }
                }
            }
            .navigationTitle("Import events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import \(chosen.count)") {
                        let n = bridge.importEvents(candidates.filter { chosen.contains($0.id) }, categories: categories, into: context)
                        result = "Imported \(n) event\(n == 1 ? "" : "s"). Already-imported events were skipped."
                        chosen = []
                    }
                    .disabled(chosen.isEmpty)
                }
            }
            .onAppear { bridge.refreshStatus() }
        }
    }

    private func load() {
        candidates = bridge.candidates(from: from, to: to, calendarIDs: selectedCalendars)
        let existing = Set(context.all(CalendarEvent.self).compactMap(\.externalIdentifier))
        candidates.removeAll { existing.contains($0.id) }
        chosen = Set(candidates.map(\.id))
        result = candidates.isEmpty ? "No new events in that range." : nil
    }
}
