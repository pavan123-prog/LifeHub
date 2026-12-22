import SwiftUI

/// Shared look: grouped background, rounded cards, quiet shadows, SF Pro, one colour per category.
enum DS {
    static let radius: CGFloat = 18
    static let spacing: CGFloat = 16
    static let cardPadding: CGFloat = 16
}

struct CardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .padding(DS.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05), radius: 10, y: 4)
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }
}

struct CardHeader: View {
    var title: String
    var symbol: String
    var tint: Color = .accentColor
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint).font(.subheadline.weight(.semibold))
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            if let trailing { Text(trailing).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

struct StatTile: View {
    var label: String
    var value: String
    var tint: Color = .primary
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            if let caption { Text(caption).font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CategoryDot: View {
    var color: Color
    var size: CGFloat = 10
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

struct Pill: View {
    var text: String
    var color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.borderedProminent).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

struct ProgressBar: View {
    var fraction: Double
    var tint: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule().fill(tint).frame(width: max(6, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 8)
        .animation(.spring(duration: 0.4), value: fraction)
    }
}

/// A row showing an event / shift occurrence.
struct OccurrenceRow: View {
    var occurrence: Occurrence
    var showDate = false
    var hasConflict = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(occurrence.category.color).frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(occurrence.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if hasConflict { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.caption) }
                }
                Text(timeText).font(.caption).foregroundStyle(.secondary)
                if !occurrence.location.isEmpty {
                    Label(occurrence.location, systemImage: "mappin").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: occurrence.category.symbol).foregroundStyle(occurrence.category.color).font(.caption)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    var timeText: String {
        if occurrence.isAllDay {
            return showDate ? occurrence.start.formatted(.dateTime.weekday().day().month()) + " · All day" : "All day"
        }
        let t = "\(occurrence.start.formatted(date: .omitted, time: .shortened)) – \(occurrence.end.formatted(date: .omitted, time: .shortened))"
        return showDate ? occurrence.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) + " · " + t : t
    }
}

extension Decimal {
    var aud: String { AUD.string(self) }
    var audShort: String { AUD.short(self) }
}

/// A text field for dollar amounts that edits a Decimal.
struct MoneyField: View {
    var title: String
    @Binding var value: Decimal
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0.00", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focused)
                .frame(maxWidth: 140)
                .onChange(of: text) { _, new in
                    let cleaned = new.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
                    if let d = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")) { value = d }
                    else if cleaned.isEmpty { value = 0 }
                }
        }
        .onAppear { text = value == 0 ? "" : NSDecimalNumber(decimal: value).stringValue }
        .onChange(of: value) { _, new in
            if !focused { text = new == 0 ? "" : NSDecimalNumber(decimal: new).stringValue }
        }
    }
}

/// Minutes stepper shown as "1h 30m".
struct MinutesStepper: View {
    var title: String
    @Binding var minutes: Int
    var step = 5
    var range: ClosedRange<Int> = 0...240

    var body: some View {
        Stepper(value: $minutes, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text(minutes == 0 ? "None" : HoursFormat.string(minutes: minutes)).foregroundStyle(.secondary)
            }
        }
    }
}
