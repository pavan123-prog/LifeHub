import SwiftUI
import SwiftData

struct CalendarScreen: View {
    enum Mode: String, CaseIterable, Identifiable {
        case day = "Day", week = "Week", month = "Month"
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var router: Router
    @Query(sort: \CalendarEvent.start) private var events: [CalendarEvent]
    @Query private var shifts: [Shift]
    @State private var mode: Mode = .month
    @State private var selected = Calendar.app.startOfDay(for: .now)
    @State private var editing: CalendarEvent?
    @State private var editingShift: Shift?
    @State private var pendingDelete: Occurrence?
    @State private var showImport = false
    @State private var showCourses = false
    @State private var editingCourse: Course?
    @Query private var courses: [Course]

    private let cal = Calendar.app

    var body: some View {
        NavigationStack {
            let range = visibleRange
            let occurrences = ScheduleExpander.occurrences(of: events, from: range.lowerBound, to: range.upperBound)
            let conflicts = ConflictDetector.conflicts(in: occurrences)
            let conflictIDs = Set(conflicts.flatMap { [$0.first.id, $0.second.id] })

            List {
                Section {
                    Picker("View", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if !conflicts.isEmpty {
                    Section {
                        ForEach(conflicts.prefix(4)) { c in
                            Label { Text(c.message).font(.subheadline) } icon: {
                                Image(systemName: c.kind == .overlap ? "exclamationmark.triangle.fill" : "figure.walk")
                                    .foregroundStyle(c.severity == .high ? .red : .orange)
                            }
                        }
                    } header: { Text("Clashes") }
                }

                switch mode {
                case .month:
                    Section {
                        MonthGrid(month: selected, selected: $selected, occurrences: occurrences)
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    }
                    daySection(selected, occurrences: occurrences, conflictIDs: conflictIDs)
                case .week:
                    weekSections(occurrences: occurrences, conflictIDs: conflictIDs)
                case .day:
                    daySection(selected, occurrences: occurrences, conflictIDs: conflictIDs)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack {
                        Button { step(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous")
                        Button("Today") { selected = cal.startOfDay(for: .now) }
                        Button { step(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showCourses = true } label: { Image(systemName: "graduationcap") }.accessibilityLabel("Courses")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { router.sheet = .newEvent(selected) } label: { Label("New event", systemImage: "calendar.badge.plus") }
                        Button { router.sheet = .newShift(selected) } label: { Label("New shift", systemImage: "cart") }
                        Button { showCourses = true } label: { Label("Courses & assessments", systemImage: "graduationcap") }
                        Button { showImport = true } label: { Label("Import from Apple Calendar", systemImage: "square.and.arrow.down") }
                    } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                }
            }
            .sheet(item: $editing) { EventFormView(event: $0, defaultDate: nil) }
            .sheet(item: $editingShift) { ShiftFormView(shift: $0, defaultDate: nil) }
            .sheet(isPresented: $showImport) { CalendarImportView() }
            .sheet(isPresented: $showCourses) { NavigationStack { CoursesView() } }
            .sheet(item: $editingCourse) { c in NavigationStack { CourseEditView(course: c).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { editingCourse = nil } } } } }
            .confirmationDialog("Delete event", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                presenting: pendingDelete) { occ in
                if let event = events.first(where: { $0.id == occ.eventID }) {
                    if event.recurrence != .none {
                        Button("Delete this occurrence only", role: .destructive) {
                            event.excludedDates.append(occ.start)
                            AppCoordinator.afterChange(context)
                        }
                        Button("Delete all occurrences", role: .destructive) { ShiftSync.deleteEvent(event, in: context) }
                    } else {
                        Button(event.shiftID != nil ? "Delete event and shift" : "Delete", role: .destructive) {
                            ShiftSync.deleteEvent(event, in: context)
                        }
                    }
                }
            }
        }
    }

    // MARK: Sections

    @ViewBuilder
    private func daySection(_ day: Date, occurrences: [Occurrence], conflictIDs: Set<String>) -> some View {
        let end = cal.date(byAdding: .day, value: 1, to: day)!
        let items = occurrences.filter { $0.start < end && $0.end > day }
        Section {
            if items.isEmpty {
                Button { router.sheet = .newEvent(day) } label: {
                    Label("Nothing on. Add an event", systemImage: "plus")
                }
            } else {
                ForEach(items) { o in
                    Button { open(o) } label: { OccurrenceRow(occurrence: o, hasConflict: conflictIDs.contains(o.id)) }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) { pendingDelete = o } label: { Label("Delete", systemImage: "trash") }
                        }
                }
            }
        } header: {
            Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        }
    }

    @ViewBuilder
    private func weekSections(occurrences: [Occurrence], conflictIDs: Set<String>) -> some View {
        let start = cal.startOfWeek(for: selected)
        let days = (0..<7).map { cal.date(byAdding: .day, value: $0, to: start)! }
        Section("Week overview") {
            WeekOverview(occurrences: occurrences.filter { $0.start >= start && $0.start < cal.date(byAdding: .day, value: 7, to: start)! })
        }
        ForEach(days, id: \.self) { d in
            daySection(d, occurrences: occurrences, conflictIDs: conflictIDs)
        }
    }

    // MARK: Helpers

    private var visibleRange: Range<Date> {
        switch mode {
        case .day:
            return selected..<cal.date(byAdding: .day, value: 1, to: selected)!
        case .week:
            let s = cal.startOfWeek(for: selected)
            return s..<cal.date(byAdding: .day, value: 7, to: s)!
        case .month:
            let m = cal.dateInterval(of: .month, for: selected)!
            // Include the leading/trailing days shown in the grid.
            return cal.startOfWeek(for: m.start)..<cal.date(byAdding: .day, value: 7, to: cal.startOfWeek(for: m.end))!
        }
    }

    private var title: String {
        switch mode {
        case .day: return selected.formatted(.dateTime.day().month(.abbreviated))
        case .week:
            let s = cal.startOfWeek(for: selected)
            return "Week of \(s.formatted(.dateTime.day().month(.abbreviated)))"
        case .month: return selected.formatted(.dateTime.month(.wide).year())
        }
    }

    private func step(_ direction: Int) {
        let component: Calendar.Component = mode == .day ? .day : mode == .week ? .weekOfYear : .month
        selected = cal.date(byAdding: component, value: direction, to: selected) ?? selected
    }

    private func open(_ o: Occurrence) {
        if let sid = o.shiftID, let shift = shifts.first(where: { $0.id == sid }) {
            editingShift = shift
        } else if let e = events.first(where: { $0.id == o.eventID }), let cid = e.courseID, let course = courses.first(where: { $0.id == cid }) {
            editingCourse = course
        } else {
            editing = events.first { $0.id == o.eventID }
        }
    }
}

struct MonthGrid: View {
    var month: Date
    @Binding var selected: Date
    var occurrences: [Occurrence]
    private let cal = Calendar.app

    var body: some View {
        let interval = cal.dateInterval(of: .month, for: month)!
        let gridStart = cal.startOfWeek(for: interval.start)
        let days = (0..<42).map { cal.date(byAdding: .day, value: $0, to: gridStart)! }
        let weeks = Int(ceil(Double(cal.dateComponents([.day], from: gridStart, to: interval.end).day ?? 35) / 7))
        let byDay = Dictionary(grouping: occurrences) { cal.startOfDay(for: $0.start) }
        let symbols = ["M", "T", "W", "T", "F", "S", "S"]

        VStack(spacing: 6) {
            HStack {
                ForEach(0..<7, id: \.self) { i in
                    Text(symbols[i]).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(days.prefix(weeks * 7), id: \.self) { day in
                    let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
                    let isSelected = cal.isDate(day, inSameDayAs: selected)
                    let isToday = cal.isDateInToday(day)
                    let colors = Array(Set((byDay[day] ?? []).map(\.category))).sorted { $0.rawValue < $1.rawValue }.prefix(3)
                    Button { selected = day } label: {
                        VStack(spacing: 3) {
                            Text("\(cal.component(.day, from: day))")
                                .font(.callout.weight(isToday ? .bold : .regular))
                                .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : (inMonth ? .primary : .secondary)))
                                .frame(width: 32, height: 32)
                                .background(isSelected ? Color.accentColor : .clear, in: Circle())
                            HStack(spacing: 2) {
                                ForEach(Array(colors), id: \.self) { CategoryDot(color: $0.color, size: 5) }
                            }
                            .frame(height: 5)
                        }
                        .frame(maxWidth: .infinity)
                        .opacity(inMonth ? 1 : 0.45)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(byDay[day]?.count ?? 0) events")
                }
            }
        }
    }
}

/// Hours per category for the week.
struct WeekOverview: View {
    var occurrences: [Occurrence]
    var body: some View {
        let timed = occurrences.filter { !$0.isAllDay }
        let byCat = Dictionary(grouping: timed, by: \.category).mapValues { list in
            list.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) }
        }
        let deadlines = occurrences.filter { $0.kind == .assignment || $0.kind == .exam }.count
        VStack(alignment: .leading, spacing: 8) {
            ForEach(EventCategory.allCases) { c in
                if let m = byCat[c], m > 0 {
                    HStack {
                        CategoryDot(color: c.color)
                        Text(c.label)
                        Spacer()
                        Text(HoursFormat.string(minutes: m)).foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
            }
            if deadlines > 0 {
                Label("\(deadlines) deadline\(deadlines == 1 ? "" : "s") or exam\(deadlines == 1 ? "" : "s") this week", systemImage: "flag.fill")
                    .font(.subheadline).foregroundStyle(.red)
            }
            if timed.isEmpty && deadlines == 0 {
                Text("Nothing scheduled this week.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
