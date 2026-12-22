import Foundation
import SwiftData
import WidgetKit

/// Keeps the three areas in step: shift ↔ calendar event, pay ↔ forecast, data ↔ widgets and reminders.
@MainActor
enum ShiftSync {
    /// Saves a shift and creates or updates its calendar event.
    static func save(_ shift: Shift, in context: ModelContext) {
        if shift.modelContext == nil { context.insert(shift) }
        let events = context.all(CalendarEvent.self)
        let existing = events.first { $0.id == shift.eventID } ?? events.first { $0.shiftID == shift.id }

        if shift.status == .cancelled {
            if let e = existing { context.delete(e) }
            shift.eventID = nil
        } else {
            let employerName = shift.employer?.name ?? "Shift"
            let title = shift.department.isEmpty ? employerName : "\(employerName) · \(shift.department)"
            let event = existing ?? CalendarEvent(title: title, start: shift.start, end: shift.end,
                                                  category: shift.employer?.category ?? .otherWork, kind: .shift)
            event.title = title
            event.start = shift.start
            event.end = shift.end
            event.category = shift.employer?.category ?? .otherWork
            event.kind = .shift
            event.shiftID = shift.id
            event.location = shift.department
            event.notes = shift.notes
            if existing == nil {
                event.reminderOffsets = [60]
                event.travelMinutes = AppSettings.defaultTravelMinutes
                context.insert(event)
            }
            shift.eventID = event.id
        }
        AppCoordinator.afterChange(context)
    }

    static func delete(_ shift: Shift, in context: ModelContext) {
        let events = context.all(CalendarEvent.self)
        if let e = events.first(where: { $0.id == shift.eventID || $0.shiftID == shift.id }) {
            CalendarBridge.shared.removeFromAppleCalendar(e)
            context.delete(e)
        }
        context.delete(shift)
        AppCoordinator.afterChange(context)
    }

    /// Deleting a shift's event from the calendar deletes the shift too.
    static func deleteEvent(_ event: CalendarEvent, in context: ModelContext) {
        if let sid = event.shiftID, let shift = context.all(Shift.self).first(where: { $0.id == sid }) {
            context.delete(shift)
        }
        // A class or assessment deleted from the calendar is removed from its course too.
        if let lid = event.linkedItemID {
            if let c = context.all(CourseClass.self).first(where: { $0.id == lid }) { context.delete(c) }
            if let a = context.all(Assessment.self).first(where: { $0.id == lid }) { context.delete(a) }
        }
        CalendarBridge.shared.removeFromAppleCalendar(event)
        context.delete(event)
        AppCoordinator.afterChange(context)
    }

    /// Editing a shift event's time in the calendar moves the shift with it.
    static func eventChanged(_ event: CalendarEvent, in context: ModelContext) {
        if let sid = event.shiftID, let shift = context.all(Shift.self).first(where: { $0.id == sid }) {
            shift.start = event.start
            shift.end = event.end
        }
        AppCoordinator.afterChange(context)
    }
}

@MainActor
enum AppCoordinator {
    /// Call after any change to data. Saves, then refreshes reminders, widgets, Apple Calendar and Live Activities.
    static func afterChange(_ context: ModelContext) {
        do { try context.save() } catch { ErrorCenter.shared.report("Couldn't save: \(error.localizedDescription)") }
        RecurringEngine.materializeDue(context)
        WidgetWriter.write(context)
        Task {
            await NotificationService.shared.reschedule(context)
            if AppSettings.appleCalendarSync { await CalendarBridge.shared.pushAll(context) }
            LiveActivityManager.sync(context)
        }
    }

    /// Run at launch and whenever the app comes to the foreground.
    static func refresh(_ context: ModelContext) {
        RecurringEngine.materializeDue(context)
        WidgetWriter.write(context)
        Task {
            await NotificationService.shared.reschedule(context)
            LiveActivityManager.sync(context)
        }
    }
}

@MainActor
enum RecurringEngine {
    /// Turns due recurring items into real transactions (rent, subscriptions, regular income).
    static func materializeDue(_ context: ModelContext, now: Date = .now) {
        let items = context.all(RecurringItem.self).filter { $0.active && $0.autoCreate && $0.nextDate <= now }
        guard !items.isEmpty else { return }
        let accounts = context.all(Account.self)
        for item in items {
            var guardCount = 0
            while item.nextDate <= now, guardCount < 60 {
                let account = accounts.first { $0.id == item.accountID } ?? accounts.first { $0.type == .everyday }
                let t = MoneyTransaction(date: item.nextDate, amount: item.amount, direction: item.direction,
                                         category: item.category, payee: item.name, account: account)
                t.recurringID = item.id
                context.insert(t)
                item.nextDate = item.frequency.next(after: item.nextDate)
                guardCount += 1
            }
        }
        try? context.save()
    }
}

@MainActor
enum WidgetWriter {
    static func write(_ context: ModelContext, now: Date = .now) {
        let cal = Calendar.app
        let weekAhead = cal.date(byAdding: .day, value: 7, to: now)!
        let occurrences = ScheduleExpander.occurrences(of: context.all(CalendarEvent.self),
                                                       from: cal.startOfDay(for: now), to: weekAhead)
        let items = occurrences.prefix(40).map {
            WidgetSnapshot.Item(id: $0.id, title: $0.title, start: $0.start, end: $0.end, category: $0.category.rawValue,
                                location: $0.location, isShift: $0.isShift, isAllDay: $0.isAllDay)
        }
        let holidays = context.holidayInputs()
        let employers = context.all(Employer.self)
        let shifts = context.all(Shift.self)
        let week = PayService.weekSummary(employers: employers, shifts: shifts, weekContaining: now, holidays: holidays)
        let finance = FinanceSnapshot(accounts: context.all(Account.self), transactions: context.all(MoneyTransaction.self),
                                      recurring: context.all(RecurringItem.self), budgets: [], goals: [],
                                      employers: employers, shifts: shifts, holidays: holidays, now: now)
        let snapshot = WidgetSnapshot(generatedAt: now, items: Array(items),
                                      weekGross: week.gross.asDouble, weekNet: week.net.asDouble,
                                      weekHours: Decimal(minutes: week.paidMinutes).asDouble,
                                      safeToSpend: finance.safeToSpend.asDouble,
                                      monthIncome: finance.monthIncome.asDouble,
                                      monthSpent: finance.monthExpenses.asDouble)
        do {
            try snapshot.save()
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            ErrorCenter.shared.report("Widgets couldn't be updated: \(error.localizedDescription)")
        }
    }
}
