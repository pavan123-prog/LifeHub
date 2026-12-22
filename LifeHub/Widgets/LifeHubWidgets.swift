import WidgetKit
import SwiftUI
import ActivityKit

@main
struct LifeHubWidgetBundle: WidgetBundle {
    var body: some Widget {
        NextUpWidget()
        TodayWidget()
        ShiftLiveActivity()
    }
}

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
    var isPlaceholder = false
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .placeholder, isPlaceholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .placeholder, isPlaceholder: WidgetSnapshot.load() == nil))
    }

    /// One entry now and one at each start/end in the next day, so "next up" moves on by itself.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snap = WidgetSnapshot.load() ?? WidgetSnapshot(generatedAt: .now, items: [], weekGross: 0, weekNet: 0,
                                                           weekHours: 0, safeToSpend: nil, monthIncome: 0, monthSpent: 0)
        let now = Date()
        let tomorrow = now.addingTimeInterval(86400)
        var dates = Set<Date>([now])
        for item in snap.items where item.end > now && item.start < tomorrow {
            if item.start > now { dates.insert(item.start) }
            dates.insert(item.end)
        }
        // Refresh at midnight so "today" rolls over.
        if let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) {
            dates.insert(midnight)
        }
        let entries = dates.sorted().prefix(40).map { SnapshotEntry(date: $0, snapshot: snap) }
        completion(Timeline(entries: Array(entries), policy: .after(now.addingTimeInterval(4 * 3600))))
    }
}

// MARK: - Next up (Home small + Lock Screen)

struct NextUpWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextUp", provider: SnapshotProvider()) { entry in
            NextUpView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "lifehub://calendar"))
        }
        .configurationDisplayName("Next up")
        .description("Your next class, shift or deadline.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct NextUpView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SnapshotEntry

    private var next: WidgetSnapshot.Item? {
        entry.snapshot.items.first { !$0.isAllDay && $0.end > entry.date }
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            if let n = next {
                Text("\(Image(systemName: CategoryStyle.symbol(n.category))) \(n.start.formatted(date: .omitted, time: .shortened)) \(n.title)")
            } else {
                Text("Nothing coming up")
            }
        case .accessoryCircular:
            if let n = next {
                VStack(spacing: 0) {
                    Image(systemName: CategoryStyle.symbol(n.category)).font(.caption)
                    Text(n.start, style: .time).font(.system(size: 11, weight: .semibold)).minimumScaleFactor(0.6)
                }
                .widgetAccentable()
            } else {
                Image(systemName: "checkmark.circle")
            }
        case .accessoryRectangular:
            if let n = next {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Image(systemName: CategoryStyle.symbol(n.category))
                        Text(n.start <= entry.date ? "Now" : relative(n.start)).font(.caption2.weight(.semibold))
                    }
                    .widgetAccentable()
                    Text(n.title).font(.headline).lineLimit(1)
                    Text("\(n.start.formatted(date: .omitted, time: .shortened))–\(n.end.formatted(date: .omitted, time: .shortened))\(n.location.isEmpty ? "" : " · \(n.location)")")
                        .font(.caption2).lineLimit(1)
                }
            } else {
                Text("Nothing coming up").font(.headline)
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                if let n = next {
                    Label(n.start <= entry.date ? "Now" : "Next", systemImage: CategoryStyle.symbol(n.category))
                        .font(.caption.weight(.semibold)).foregroundStyle(CategoryStyle.color(n.category))
                    Text(n.title).font(.headline).lineLimit(3)
                    Spacer(minLength: 0)
                    Text(n.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())).font(.caption).foregroundStyle(.secondary)
                    if n.start > entry.date {
                        Text(n.start, style: .relative).font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.green)
                    Text("Nothing coming up").font(.headline)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func relative(_ d: Date) -> String {
        let mins = Int(d.timeIntervalSince(entry.date) / 60)
        if mins < 60 { return "in \(max(mins, 1)) min" }
        if Calendar.current.isDate(d, inSameDayAs: entry.date) { return "at \(d.formatted(date: .omitted, time: .shortened))" }
        return d.formatted(.dateTime.weekday(.abbreviated))
    }
}

// MARK: - Today (Home medium / large)

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: SnapshotProvider()) { entry in
            TodayView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "lifehub://home"))
        }
        .configurationDisplayName("Today")
        .description("Today's schedule and this week's pay.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SnapshotEntry

    var body: some View {
        let cal = Calendar.current
        let today = entry.snapshot.items.filter { cal.isDate($0.start, inSameDayAs: entry.date) && $0.end > entry.date }
        let later = entry.snapshot.items.filter { !cal.isDate($0.start, inSameDayAs: entry.date) && $0.start > entry.date }
        let limit = family == .systemLarge ? 7 : 3

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.date.formatted(.dateTime.weekday(.wide))).font(.caption.weight(.semibold)).foregroundStyle(.red)
                    Text(entry.date.formatted(.dateTime.day().month())).font(.headline)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("This week").font(.caption2).foregroundStyle(.secondary)
                    Text(entry.snapshot.weekGross, format: .currency(code: "AUD").precision(.fractionLength(0)))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                }
            }
            if today.isEmpty {
                Text("Nothing else today").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(today.prefix(limit)) { row($0) }
            if family == .systemLarge, !later.isEmpty {
                Text("Coming up").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
                ForEach(later.prefix(max(0, limit - today.count + 2))) { row($0, showDay: true) }
            }
            Spacer(minLength: 0)
            if family == .systemLarge, let safe = entry.snapshot.safeToSpend {
                HStack {
                    Text("Safe to spend this month").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(safe, format: .currency(code: "AUD").precision(.fractionLength(0))).font(.caption.weight(.semibold))
                }
            }
        }
    }

    private func row(_ item: WidgetSnapshot.Item, showDay: Bool = false) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(CategoryStyle.color(item.category)).frame(width: 4, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.caption.weight(.semibold)).lineLimit(1)
                Text(item.isAllDay ? "All day" : (showDay ? item.start.formatted(.dateTime.weekday(.abbreviated)) + " " : "")
                     + "\(item.start.formatted(date: .omitted, time: .shortened))–\(item.end.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

// MARK: - Live Activity

struct ShiftLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "cart.fill").font(.title2).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(context.attributes.employerName)\(context.attributes.department.isEmpty ? "" : " · \(context.attributes.department)")")
                        .font(.headline)
                    if context.state.start > .now {
                        Text("Starts ") + Text(context.state.start, style: .relative)
                    } else {
                        Text("Finishes at \(context.state.end.formatted(date: .omitted, time: .shortened))")
                    }
                    ProgressView(timerInterval: context.state.start...context.state.end, countsDown: false)
                        .tint(.green)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(context.state.estimatedPay, format: .currency(code: "AUD")).font(.headline)
                    Text("est. pay").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding()
            .activityBackgroundTint(Color(.systemBackground).opacity(0.8))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.employerName, systemImage: "cart.fill").font(.caption).foregroundStyle(.green)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.estimatedPay, format: .currency(code: "AUD")).font(.caption.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(timerInterval: context.state.start...context.state.end, countsDown: false).tint(.green)
                }
            } compactLeading: {
                Image(systemName: "cart.fill").foregroundStyle(.green)
            } compactTrailing: {
                Text(timerInterval: context.state.start...context.state.end, countsDown: true)
                    .monospacedDigit().frame(width: 52)
            } minimal: {
                Image(systemName: "cart.fill").foregroundStyle(.green)
            }
        }
    }
}
