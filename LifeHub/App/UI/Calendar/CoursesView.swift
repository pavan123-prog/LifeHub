import SwiftUI
import SwiftData

/// This semester's courses, their weekly classes and assessments.
struct CoursesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Course.createdAt) private var courses: [Course]
    @Query(sort: \Assessment.due) private var assessments: [Assessment]
    @State private var adding = false

    var body: some View {
        List {
            let upcoming = assessments.filter { !$0.done && $0.due.addingTimeInterval(Double($0.durationMinutes) * 60) > .now }.prefix(5)
            Section("Next deadlines") {
                if upcoming.isEmpty {
                    Text("No upcoming assessments.").foregroundStyle(.secondary)
                }
                ForEach(Array(upcoming)) { a in
                    NavigationLink { AssessmentFormView(course: a.course, assessment: a) } label: { AssessmentRow(assessment: a, showCourse: true) }
                }
            }
            ForEach(courses) { c in
                Section {
                    NavigationLink { CourseEditView(course: c) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.code).font(.headline)
                            if !c.name.isEmpty { Text(c.name).font(.subheadline).foregroundStyle(.secondary) }
                            Text("\(c.sortedClasses.count) class\(c.sortedClasses.count == 1 ? "" : "es") a week · \(c.sortedAssessments.count) assessments")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if courses.isEmpty {
                EmptyStateView(symbol: "graduationcap", title: "Add your courses",
                               message: "Add each course you're taking this semester, then its weekly classes and its assignments, quizzes and exams.",
                               actionTitle: "Add course") { adding = true }
            }
        }
        .navigationTitle("Courses")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add course")
            }
        }
        .sheet(isPresented: $adding) { NavigationStack { CourseEditView(course: nil) } }
    }
}

struct AssessmentRow: View {
    var assessment: Assessment
    var showCourse = false

    var body: some View {
        let days = Calendar.app.dateComponents([.day], from: Calendar.app.startOfDay(for: .now),
                                               to: Calendar.app.startOfDay(for: assessment.due)).day ?? 0
        HStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 2).fill(assessment.isExam ? Color.red : .orange).frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text((assessment.done ? "✓ " : "") + (showCourse ? "\(assessment.course?.code ?? "") " : "") + assessment.title)
                    .font(.subheadline.weight(.semibold))
                Text("\(assessment.type) · \(assessment.due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))\(assessment.weight > 0 ? " · \(NSDecimalNumber(decimal: assessment.weight).stringValue)%" : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !assessment.done {
                Text(days < 0 ? "past" : days == 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days")
                    .font(.caption.weight(.semibold)).foregroundStyle(days <= 2 ? .red : .secondary)
            }
        }
        .opacity(assessment.done ? 0.5 : 1)
    }
}

struct CourseEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let course: Course?

    @State private var code = ""
    @State private var name = ""
    @State private var start = Calendar.app.startOfWeek(for: .now)
    @State private var end = Calendar.app.date(byAdding: .day, value: 12 * 7 - 3, to: Calendar.app.startOfWeek(for: .now))!
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var addingClass = false
    @State private var addingAssessment = false

    var body: some View {
        Form {
            Section {
                TextField("Course code (e.g. COMP SCI 7XXX)", text: $code)
                    .textInputAutocapitalization(.characters)
                TextField("Course name", text: $name)
                DatePicker("First day of classes", selection: $start, displayedComponents: .date)
                DatePicker("Last day of classes", selection: $end, in: start..., displayedComponents: .date)
            } footer: {
                Text("Use your semester's teaching dates. To skip a class in the mid-semester break, delete that one occurrence from the calendar.")
            }

            if let course {
                Section("Weekly classes") {
                    ForEach(course.sortedClasses) { c in
                        NavigationLink { ClassFormView(course: course, item: c) } label: {
                            VStack(alignment: .leading) {
                                Text(c.type).font(.subheadline.weight(.semibold))
                                Text(c.timeText + (c.location.isEmpty ? "" : " · \(c.location)")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button { addingClass = true } label: { Label("Add class", systemImage: "plus") }
                }
                Section {
                    ForEach(course.sortedAssessments) { a in
                        NavigationLink { AssessmentFormView(course: course, assessment: a) } label: { AssessmentRow(assessment: a) }
                    }
                    Button { addingAssessment = true } label: { Label("Add assignment, quiz or exam", systemImage: "plus") }
                } header: {
                    Text("Assessments")
                } footer: {
                    if course.totalWeight > 0 { Text("\(NSDecimalNumber(decimal: course.totalWeight).stringValue)% of the course entered.") }
                }
                Section { Button("Delete course", role: .destructive) { confirmDelete = true } }
            } else {
                Section { Text("Save the course, then add its classes and assessments.").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle(course == nil ? "New course" : code)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if course == nil { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(code.trimmingCharacters(in: .whitespaces).isEmpty || end < start)
            }
        }
        .sheet(isPresented: $addingClass) { if let course { NavigationStack { ClassFormView(course: course, item: nil) } } }
        .sheet(isPresented: $addingAssessment) { if let course { NavigationStack { AssessmentFormView(course: course, assessment: nil) } } }
        .confirmationDialog("Delete \(code) with all its classes and assessments?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let course { CourseSync.delete(course, in: context) }
                dismiss()
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let c = course { code = c.code; name = c.name; start = c.startDate; end = c.endDate }
        }
    }

    private func save() {
        let c = course ?? Course(code: code, name: name, startDate: start, endDate: end)
        c.code = code.trimmingCharacters(in: .whitespaces)
        c.name = name
        c.startDate = Calendar.app.startOfDay(for: start)
        c.endDate = Calendar.app.startOfDay(for: end)
        CourseSync.sync(c, in: context)
        dismiss()
    }
}

struct ClassFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let course: Course
    let item: CourseClass?

    @State private var type = "Lecture"
    @State private var weekday = 2
    @State private var startTime = Calendar.app.date(bySettingHour: 9, minute: 0, second: 0, of: .now)!
    @State private var endTime = Calendar.app.date(bySettingHour: 10, minute: 0, second: 0, of: .now)!
    @State private var location = ""
    @State private var loaded = false

    private let types = ["Lecture", "Tutorial", "Practical", "Workshop", "Seminar", "Lab"]
    private let days = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        Form {
            Picker("Type", selection: $type) { ForEach(types, id: \.self) { Text($0) } }
            Picker("Day", selection: $weekday) { ForEach(days, id: \.self) { Text(Calendar.app.weekdaySymbols[$0 - 1]).tag($0) } }
            DatePicker("Starts", selection: $startTime, displayedComponents: .hourAndMinute)
            DatePicker("Ends", selection: $endTime, displayedComponents: .hourAndMinute)
            TextField("Room", text: $location)
            if item != nil {
                Section { Button("Delete class", role: .destructive) { if let item { CourseSync.deleteClass(item, in: context) }; dismiss() } }
            }
        }
        .navigationTitle("\(course.code) class")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if item == nil { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(minutes(endTime) <= minutes(startTime)) }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let c = item {
                type = c.type; weekday = c.weekday; location = c.location
                startTime = Calendar.app.date(bySettingHour: c.startMinute / 60, minute: c.startMinute % 60, second: 0, of: .now)!
                endTime = Calendar.app.date(bySettingHour: c.endMinute / 60, minute: c.endMinute % 60, second: 0, of: .now)!
            }
        }
    }

    private func minutes(_ d: Date) -> Int {
        let c = Calendar.app.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func save() {
        let c = item ?? CourseClass(course: course, type: type, weekday: weekday, startMinute: minutes(startTime), endMinute: minutes(endTime), location: location)
        c.type = type; c.weekday = weekday; c.startMinute = minutes(startTime); c.endMinute = minutes(endTime); c.location = location
        if item == nil { context.insert(c); c.course = course }
        CourseSync.sync(course, in: context)
        dismiss()
    }
}

struct AssessmentFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CalendarEvent.start) private var events: [CalendarEvent]
    let course: Course?
    let assessment: Assessment?

    @State private var type = "Assignment"
    @State private var title = ""
    @State private var due = Calendar.app.date(bySettingHour: 23, minute: 59, second: 0, of: .now.addingTimeInterval(7 * 86400))!
    @State private var duration = 120
    @State private var weight: Decimal = 0
    @State private var done = false
    @State private var loaded = false

    private let types = ["Assignment", "Quiz", "Exam", "Presentation", "Report"]

    var body: some View {
        Form {
            Section {
                Picker("Type", selection: $type) { ForEach(types, id: \.self) { Text($0) } }
                TextField("Title (e.g. Assignment 2)", text: $title)
                DatePicker(type == "Exam" ? "Starts" : "Due", selection: $due)
                if type == "Exam" {
                    Stepper("Length: \(HoursFormat.string(minutes: duration))", value: $duration, in: 30...300, step: 15)
                }
                HStack {
                    Text("Weight")
                    Spacer()
                    TextField("0", value: $weight, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 60)
                    Text("%").foregroundStyle(.secondary)
                }
                Toggle("Done", isOn: $done)
            } footer: {
                Text(type == "Exam" ? "You'll be reminded a day before and 2 hours before." : "You'll be reminded a week before and a day before.")
            }
            if type == "Exam", !clashes.isEmpty {
                Section("Clashes") {
                    ForEach(clashes) { o in
                        Label("\(o.title), \(o.start.formatted(date: .omitted, time: .shortened))–\(o.end.formatted(date: .omitted, time: .shortened))",
                              systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.subheadline)
                    }
                }
            }
            if assessment != nil {
                Section { Button("Delete", role: .destructive) { if let assessment { CourseSync.deleteAssessment(assessment, in: context) }; dismiss() } }
            }
        }
        .navigationTitle(assessment == nil ? "New assessment" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if assessment == nil { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(course == nil) }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let a = assessment {
                type = a.type; title = a.title; due = a.due; duration = a.durationMinutes > 0 ? a.durationMinutes : 120; weight = a.weight; done = a.done
            }
        }
    }

    private var clashes: [Occurrence] {
        let end = due.addingTimeInterval(Double(duration) * 60)
        let occ = ScheduleExpander.occurrences(of: events, from: Calendar.app.startOfDay(for: due), to: end.addingTimeInterval(86400))
        let own = events.first { $0.linkedItemID == assessment?.id && assessment != nil }?.id
        return ConflictDetector.clashes(start: due, end: end, travelMinutes: 0, excluding: own, in: occ)
    }

    private func save() {
        guard let course else { return }
        let a = assessment ?? Assessment(course: course, type: type, title: title, due: due, durationMinutes: 0, weight: weight)
        a.type = type
        a.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? type : title.trimmingCharacters(in: .whitespaces)
        a.due = due
        a.durationMinutes = type == "Exam" ? duration : 0
        a.weight = weight
        a.done = done
        if assessment == nil { context.insert(a); a.course = course }
        CourseSync.sync(course, in: context)
        dismiss()
    }
}
