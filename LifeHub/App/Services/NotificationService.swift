import Foundation
import SwiftData
import UserNotifications

/// Local notifications: event reminders, travel ("leave now") alerts, bill reminders and budget alerts.
@MainActor
final class NotificationService {
    static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()
    /// iOS keeps at most 64 pending notifications per app; stay under it.
    private let limit = 60
    private let prefix = "lifehub."

    func requestPermission() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            ErrorCenter.shared.report("Notifications couldn't be enabled: \(error.localizedDescription)")
            return false
        }
    }

    func isAuthorized() async -> Bool {
        let s = await center.notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    /// Rebuilds every scheduled reminder for the next 14 days.
    func reschedule(_ context: ModelContext, now: Date = .now) async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard AppSettings.notificationsEnabled, await isAuthorized() else { return }

        let cal = Calendar.app
        let horizon = cal.date(byAdding: .day, value: 14, to: now)!
        var requests: [(Date, UNNotificationRequest)] = []
        let timeFormatter = DateFormatter()
        timeFormatter.timeStyle = .short

        let occurrences = ScheduleExpander.occurrences(of: context.all(CalendarEvent.self), from: now, to: horizon)
        for o in occurrences {
            for offset in o.reminderOffsets {
                let fire = o.start.addingTimeInterval(-Double(offset) * 60)
                guard fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = o.title
                content.body = offset == 0 ? "Starting now" : "Starts at \(timeFormatter.string(from: o.start))" + (o.location.isEmpty ? "" : " · \(o.location)")
                content.sound = .default
                content.threadIdentifier = o.category.rawValue
                requests.append((fire, request(id: "event.\(o.id).\(offset)", content: content, at: fire, cal: cal)))
            }
            if o.travelMinutes > 0, !o.isAllDay {
                let fire = o.start.addingTimeInterval(-Double(o.travelMinutes + 5) * 60)
                guard fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Leave in 5 minutes"
                content.body = "\(o.title) starts at \(timeFormatter.string(from: o.start)). Allow \(o.travelMinutes) min to get there."
                content.sound = .default
                content.interruptionLevel = .timeSensitive
                requests.append((fire, request(id: "travel.\(o.id)", content: content, at: fire, cal: cal)))
            }
        }

        for item in context.all(RecurringItem.self) where item.active && item.isBill && item.direction == .expense {
            for due in item.occurrences(from: now, to: horizon) {
                guard let day = cal.date(byAdding: .day, value: -item.remindDaysBefore, to: due),
                      let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = "\(item.name) due " + (item.remindDaysBefore == 0 ? "today" : "in \(item.remindDaysBefore) days")
                content.body = "\(AUD.string(item.amount)) on \(due.formatted(date: .abbreviated, time: .omitted))"
                content.sound = .default
                requests.append((fire, request(id: "bill.\(item.id).\(Int(due.timeIntervalSince1970))", content: content, at: fire, cal: cal)))
            }
        }

        // Soonest first, within the system limit.
        for (_, r) in requests.sorted(by: { $0.0 < $1.0 }).prefix(limit) {
            try? await center.add(r)
        }
    }

    private func request(id: String, content: UNMutableNotificationContent, at date: Date, cal: Calendar) -> UNNotificationRequest {
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        return UNNotificationRequest(identifier: prefix + id, content: content, trigger: trigger)
    }

    /// Immediate alert when a budget crosses its threshold (once per budget per period).
    func checkBudgets(_ context: ModelContext, now: Date = .now) {
        guard AppSettings.budgetAlertsEnabled else { return }
        let snapshot = FinanceSnapshot(accounts: [], transactions: context.all(MoneyTransaction.self), recurring: [],
                                       budgets: context.all(Budget.self), goals: [], employers: [], shifts: [],
                                       holidays: [], now: now)
        for status in snapshot.budgets where status.isNearLimit {
            let key = "\(status.periodStart.timeIntervalSince1970)-\(status.isOver ? "over" : "near")"
            guard status.budget.lastAlertKey != key else { continue }
            status.budget.lastAlertKey = key
            let content = UNMutableNotificationContent()
            content.title = status.isOver ? "\(status.budget.category.label) budget is over" : "\(status.budget.category.label) budget at \(Int(status.fraction * 100))%"
            content.body = "\(AUD.string(status.spent)) of \(AUD.string(status.budget.limit)) this \(status.budget.period == .weekly ? "week" : "month")."
            content.sound = .default
            let r = UNNotificationRequest(identifier: prefix + "budget.\(status.budget.id).\(key)", content: content,
                                          trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
            center.add(r)
        }
        try? context.save()
    }
}
