import Foundation

/// One concrete appearance of an event on the calendar (recurring events expand into many).
struct Occurrence: Identifiable, Hashable {
    var id: String          // eventID + start time
    var eventID: UUID
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var category: EventCategory
    var kind: EventKind
    var location: String
    var travelMinutes: Int
    var reminderOffsets: [Int]
    var shiftID: UUID?

    var isShift: Bool { kind == .shift || shiftID != nil }
}

enum ScheduleExpander {
    /// Expands events into occurrences overlapping [from, to).
    static func occurrences(of events: [CalendarEvent], from: Date, to: Date, calendar: Calendar = .app) -> [Occurrence] {
        var out: [Occurrence] = []
        for e in events {
            let duration = e.end.timeIntervalSince(e.start)
            let excluded = Set(e.excludedDates.map { calendar.startOfDay(for: $0) })
            func add(_ s: Date) {
                let end = s.addingTimeInterval(duration)
                guard end > from, s < to, !excluded.contains(calendar.startOfDay(for: s)) else { return }
                out.append(Occurrence(id: "\(e.id.uuidString)-\(Int(s.timeIntervalSince1970))", eventID: e.id,
                                      title: e.title, start: s, end: end, isAllDay: e.isAllDay,
                                      category: e.category, kind: e.kind, location: e.location,
                                      travelMinutes: e.travelMinutes, reminderOffsets: e.reminderOffsets,
                                      shiftID: e.shiftID))
            }
            guard e.recurrence != .none else { add(e.start); continue }
            let until = min(e.recurrenceEnd ?? to, to)
            var s = e.start
            var n = 0
            while s < until, n < 1000 {
                add(s)
                n += 1
                switch e.recurrence {
                case .daily: s = calendar.date(byAdding: .day, value: 1, to: s)!
                case .weekly: s = calendar.date(byAdding: .day, value: 7, to: s)!
                case .fortnightly: s = calendar.date(byAdding: .day, value: 14, to: s)!
                case .monthly: s = calendar.date(byAdding: .month, value: n, to: e.start)!
                case .none: s = until
                }
            }
        }
        return out.sorted { $0.start < $1.start }
    }
}

struct Conflict: Identifiable, Hashable {
    enum Kind: String { case overlap, travel }
    enum Severity: Int, Comparable {
        case low = 0, high = 1
        static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }
    var kind: Kind
    var severity: Severity
    var first: Occurrence
    var second: Occurrence
    var minutes: Int
    var id: String { "\(kind.rawValue)-\(first.id)-\(second.id)" }

    var message: String {
        switch kind {
        case .overlap:
            return "\(first.title) overlaps \(second.title) by \(HoursFormat.string(minutes: minutes))"
        case .travel:
            return minutes <= 0
                ? "No time to travel from \(first.title) to \(second.title)"
                : "Only \(minutes) min between \(first.title) and \(second.title) — you need \(second.travelMinutes) to get there"
        }
    }
}

enum ConflictDetector {
    /// Finds overlapping timed events and gaps too short for the travel time set on the later event.
    static func conflicts(in occurrences: [Occurrence]) -> [Conflict] {
        let timed = occurrences.filter { !$0.isAllDay }.sorted { $0.start < $1.start }
        var result: [Conflict] = []
        for i in timed.indices {
            let a = timed[i]
            for j in (i + 1)..<timed.count {
                let b = timed[j]
                // Stop once b starts well after a ends (allowing for travel time).
                if b.start >= a.end.addingTimeInterval(Double(max(b.travelMinutes, 0)) * 60) { break }
                if a.eventID == b.eventID { continue }
                if b.start < a.end {
                    let overlap = Int(min(a.end, b.end).timeIntervalSince(b.start) / 60)
                    guard overlap > 0 else { continue }
                    result.append(Conflict(kind: .overlap, severity: severity(a, b), first: a, second: b, minutes: overlap))
                } else if b.travelMinutes > 0 {
                    let gap = Int(b.start.timeIntervalSince(a.end) / 60)
                    if gap < b.travelMinutes {
                        result.append(Conflict(kind: .travel, severity: .low, first: a, second: b, minutes: gap))
                    }
                }
            }
        }
        return result.sorted { ($0.severity, $1.first.start) > ($1.severity, $0.first.start) }
    }

    /// Shift vs class/exam clashes are the important ones.
    static func severity(_ a: Occurrence, _ b: Occurrence) -> Conflict.Severity {
        let important: Set<EventKind> = [.universityClass, .exam, .shift]
        let pair: Set<EventKind> = [a.kind, b.kind]
        if a.isShift || b.isShift, !pair.isDisjoint(with: [.universityClass, .exam]) { return .high }
        if pair.isSubset(of: important), a.kind != b.kind { return .high }
        return .low
    }

    /// Checks a proposed time range against existing occurrences (used live in forms).
    static func clashes(start: Date, end: Date, travelMinutes: Int, excluding eventID: UUID?, in occurrences: [Occurrence]) -> [Occurrence] {
        occurrences.filter { o in
            guard !o.isAllDay, o.eventID != eventID else { return false }
            let paddedStart = start.addingTimeInterval(-Double(travelMinutes) * 60)
            return o.start < end && o.end > paddedStart
        }
    }
}
