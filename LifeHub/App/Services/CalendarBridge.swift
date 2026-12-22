import Foundation
import EventKit
import CoreGraphics
import SwiftData

/// Apple Calendar integration: import existing events, and push LifeHub events into a "LifeHub" calendar.
@MainActor
final class CalendarBridge: ObservableObject {
    static let shared = CalendarBridge()
    let store = EKEventStore()
    @Published private(set) var authorized = false

    private init() { refreshStatus() }

    func refreshStatus() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    func requestAccess() async -> Bool {
        do {
            let ok = try await store.requestFullAccessToEvents()
            refreshStatus()
            return ok
        } catch {
            ErrorCenter.shared.report("Calendar access failed: \(error.localizedDescription)")
            return false
        }
    }

    var calendars: [EKCalendar] { store.calendars(for: .event).sorted { $0.title < $1.title } }

    // MARK: Import

    struct ImportCandidate: Identifiable, Hashable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var isAllDay: Bool
        var location: String
        var calendarTitle: String
        var suggested: EventCategory
    }

    func candidates(from: Date, to: Date, calendarIDs: Set<String>) -> [ImportCandidate] {
        let cals = calendars.filter { calendarIDs.contains($0.calendarIdentifier) && $0.calendarIdentifier != AppSettings.appleCalendarID }
        guard !cals.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: cals)
        return store.events(matching: predicate).map { e in
            // Recurring events share one identifier, so the start time is added to keep each occurrence unique.
            ImportCandidate(id: "\(e.calendarItemExternalIdentifier ?? e.eventIdentifier ?? UUID().uuidString)|\(Int(e.startDate.timeIntervalSince1970))",
                            title: e.title ?? "Untitled",
                            start: e.startDate, end: e.endDate, isAllDay: e.isAllDay, location: e.location ?? "",
                            calendarTitle: e.calendar.title, suggested: Self.guessCategory(e.title ?? "", calendar: e.calendar.title))
        }.sorted { $0.start < $1.start }
    }

    /// Imports the chosen events, skipping any already imported.
    func importEvents(_ chosen: [ImportCandidate], categories: [String: EventCategory], into context: ModelContext) -> Int {
        let existing = Set(context.all(CalendarEvent.self).compactMap(\.externalIdentifier))
        var count = 0
        for c in chosen where !existing.contains(c.id) {
            let category = categories[c.id] ?? c.suggested
            let kind: EventKind = {
                let t = c.title.lowercased()
                if t.contains("exam") { return .exam }
                if t.contains("due") || t.contains("assignment") || t.contains("submission") { return .assignment }
                if category == .university { return .universityClass }
                if category == .woolworths || category == .otherWork { return .shift }
                return .other
            }()
            let e = CalendarEvent(title: c.title, start: c.start, end: c.end, category: category, kind: kind)
            e.isAllDay = c.isAllDay
            e.location = c.location
            e.externalIdentifier = c.id
            e.importedFromAppleCalendar = true
            context.insert(e)
            count += 1
        }
        AppCoordinator.afterChange(context)
        return count
    }

    static func guessCategory(_ title: String, calendar: String) -> EventCategory {
        let t = (title + " " + calendar).lowercased()
        if t.contains("woolworths") || t.contains("woolies") { return .woolworths }
        if t.contains("pinnacle") || t.contains("uber") || t.contains("shift") { return .otherWork }
        if t.contains("exam") || t.contains("due") || t.contains("deadline") || t.contains("quiz") { return .deadline }
        let uniWords = ["lecture", "tutorial", "workshop", "practical", "seminar", "comp", "compsci", "arti", "proj", "adelaide uni", "university", "myuni"]
        if uniWords.contains(where: { t.contains($0) }) { return .university }
        return .personal
    }

    // MARK: Push to Apple Calendar

    private func lifeHubCalendar() -> EKCalendar? {
        if let id = AppSettings.appleCalendarID, let cal = store.calendar(withIdentifier: id) { return cal }
        let cal = EKCalendar(for: .event, eventStore: store)
        cal.title = "LifeHub"
        cal.cgColor = CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1)
        guard let source = store.defaultCalendarForNewEvents?.source
                ?? store.sources.first(where: { $0.sourceType == .calDAV || $0.sourceType == .local }) else { return nil }
        cal.source = source
        do {
            try store.saveCalendar(cal, commit: true)
            AppSettings.appleCalendarID = cal.calendarIdentifier
            return cal
        } catch {
            ErrorCenter.shared.report("Couldn't create the LifeHub calendar: \(error.localizedDescription)")
            return nil
        }
    }

    /// Copies every LifeHub-created event (not ones imported from Apple Calendar) into the LifeHub calendar.
    func pushAll(_ context: ModelContext) async {
        refreshStatus()
        guard authorized, let cal = lifeHubCalendar() else { return }
        for e in context.all(CalendarEvent.self) where !e.importedFromAppleCalendar {
            let ek = e.externalIdentifier.flatMap { store.event(withIdentifier: $0) } ?? EKEvent(eventStore: store)
            ek.calendar = cal
            ek.title = e.title
            ek.startDate = e.start
            ek.endDate = e.end
            ek.isAllDay = e.isAllDay
            ek.location = e.location.isEmpty ? nil : e.location
            ek.notes = e.notes.isEmpty ? nil : e.notes
            ek.recurrenceRules = Self.rule(for: e).map { [$0] }
            ek.alarms = e.reminderOffsets.map { EKAlarm(relativeOffset: -Double($0) * 60) }
            do {
                try store.save(ek, span: .futureEvents, commit: false)
                e.externalIdentifier = ek.eventIdentifier
            } catch {
                ErrorCenter.shared.report("Couldn't sync \(e.title) to Apple Calendar: \(error.localizedDescription)")
            }
        }
        try? store.commit()
        try? context.save()
    }

    func removeFromAppleCalendar(_ e: CalendarEvent) {
        guard authorized, !e.importedFromAppleCalendar, let id = e.externalIdentifier,
              let ek = store.event(withIdentifier: id) else { return }
        try? store.remove(ek, span: .futureEvents, commit: true)
    }

    static func rule(for e: CalendarEvent) -> EKRecurrenceRule? {
        let end = e.recurrenceEnd.map { EKRecurrenceEnd(end: $0) }
        switch e.recurrence {
        case .none: return nil
        case .daily: return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: end)
        case .weekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: end)
        case .fortnightly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: end)
        case .monthly: return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: end)
        }
    }
}
