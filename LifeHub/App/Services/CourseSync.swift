import Foundation
import SwiftData

/// Turns courses into calendar events: each class becomes a weekly event for the teaching period,
/// each assessment a deadline (or a timed exam). Reminders, clashes, widgets and Apple Calendar then work as for any event.
@MainActor
enum CourseSync {
    static func sync(_ course: Course, in context: ModelContext) {
        if course.modelContext == nil { context.insert(course) }
        let events = context.all(CalendarEvent.self)
        let liveIDs = Set((course.classes ?? []).map(\.id) + (course.assessments ?? []).map(\.id))
        // Remove events whose class or assessment no longer exists.
        for e in events where e.courseID == course.id && !(e.linkedItemID.map(liveIDs.contains) ?? false) {
            CalendarBridge.shared.removeFromAppleCalendar(e)
            context.delete(e)
        }
        for c in course.classes ?? [] { upsertClass(c, course: course, events: events, context: context) }
        for a in course.assessments ?? [] { upsertAssessment(a, course: course, events: events, context: context) }
        AppCoordinator.afterChange(context)
    }

    static func delete(_ course: Course, in context: ModelContext) {
        for e in context.all(CalendarEvent.self) where e.courseID == course.id {
            CalendarBridge.shared.removeFromAppleCalendar(e)
            context.delete(e)
        }
        context.delete(course)
        AppCoordinator.afterChange(context)
    }

    static func deleteClass(_ c: CourseClass, in context: ModelContext) {
        let course = c.course
        context.delete(c)
        if let course { sync(course, in: context) } else { AppCoordinator.afterChange(context) }
    }

    static func deleteAssessment(_ a: Assessment, in context: ModelContext) {
        let course = a.course
        context.delete(a)
        if let course { sync(course, in: context) } else { AppCoordinator.afterChange(context) }
    }

    /// First date on or after `start` that falls on `weekday`.
    static func firstDate(onOrAfter start: Date, weekday: Int, calendar: Calendar = .app) -> Date {
        let day = calendar.startOfDay(for: start)
        let current = calendar.component(.weekday, from: day)
        return calendar.date(byAdding: .day, value: (weekday - current + 7) % 7, to: day)!
    }

    private static func event(for id: UUID, in events: [CalendarEvent]) -> CalendarEvent? {
        events.first { $0.linkedItemID == id }
    }

    private static func upsertClass(_ c: CourseClass, course: Course, events: [CalendarEvent], context: ModelContext) {
        let cal = Calendar.app
        let day = firstDate(onOrAfter: course.startDate, weekday: c.weekday, calendar: cal)
        let start = cal.date(byAdding: .minute, value: c.startMinute, to: day)!
        let end = cal.date(byAdding: .minute, value: max(c.endMinute, c.startMinute + 5), to: day)!
        let title = "\(course.code) \(c.type)"
        let e = event(for: c.id, in: events) ?? {
            let new = CalendarEvent(title: title, start: start, end: end, category: .university, kind: .universityClass)
            new.reminderOffsets = [15]
            new.travelMinutes = AppSettings.defaultTravelMinutes
            context.insert(new)
            return new
        }()
        e.title = title
        e.start = start
        e.end = end
        e.category = .university
        e.kind = .universityClass
        e.location = c.location
        e.notes = course.name
        e.recurrence = .weekly
        e.recurrenceEnd = cal.date(bySettingHour: 23, minute: 59, second: 0, of: course.endDate)
        e.courseID = course.id
        e.linkedItemID = c.id
    }

    private static func upsertAssessment(_ a: Assessment, course: Course, events: [CalendarEvent], context: ModelContext) {
        let title = "\(a.done ? "✓ " : "")\(course.code) \(a.title)\(a.weight > 0 ? " (\(NSDecimalNumber(decimal: a.weight).stringValue)%)" : "")"
        let e = event(for: a.id, in: events) ?? {
            let new = CalendarEvent(title: title, start: a.due, end: a.due, category: .deadline, kind: a.isExam ? .exam : .assignment)
            context.insert(new)
            return new
        }()
        e.title = title
        e.start = a.due
        e.end = a.isExam ? a.due.addingTimeInterval(Double(max(a.durationMinutes, 30)) * 60) : a.due
        e.category = .deadline
        e.kind = a.isExam ? .exam : .assignment
        e.notes = course.name
        e.recurrence = .none
        // Exams: a day before and 2 hours before. Others: a week before and a day before. None once it's done.
        e.reminderOffsets = a.done ? [] : (a.isExam ? [1440, 120] : [10080, 1440])
        e.travelMinutes = a.isExam ? AppSettings.defaultTravelMinutes : 0
        e.courseID = course.id
        e.linkedItemID = a.id
    }
}
