import Foundation
import SwiftData
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Starts a Live Activity for a shift that's on now (or starts within 30 minutes) and ends it afterwards.
/// iOS only lets an app start one while it's open, so this runs on launch, on foreground and after edits.
@MainActor
enum LiveActivityManager {
    static func sync(_ context: ModelContext, now: Date = .now) {
        #if canImport(ActivityKit)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let shifts = context.all(Shift.self).filter { $0.status != .cancelled }
        let current = shifts.first { $0.start.addingTimeInterval(-30 * 60) <= now && $0.end > now }

        for activity in Activity<ShiftActivityAttributes>.activities {
            let stillCurrent = current.map { activity.content.state.start == $0.start && activity.content.state.end == $0.end } ?? false
            if !stillCurrent {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }

        guard let shift = current, let employer = shift.employer,
              !Activity<ShiftActivityAttributes>.activities.contains(where: { $0.content.state.start == shift.start && $0.content.state.end == shift.end })
        else { return }

        let pay = PayService.breakdown(employer: employer, shifts: [shift], holidays: context.holidayInputs()).gross
        let state = ShiftActivityAttributes.ContentState(start: shift.start, end: shift.end,
                                                         estimatedPay: pay.asDouble, breakMinutes: shift.unpaidBreakMinutes)
        let attributes = ShiftActivityAttributes(employerName: employer.name, department: shift.department)
        do {
            _ = try Activity.request(attributes: attributes,
                                     content: ActivityContent(state: state, staleDate: shift.end.addingTimeInterval(15 * 60)),
                                     pushType: nil)
        } catch {
            // Not fatal: Live Activities can be turned off per app in Settings.
        }
        #endif
    }
}
