import Foundation
import SwiftUI

/// A small JSON file the app writes after every change. Widgets read it, so they never touch the database.
struct WidgetSnapshot: Codable {
    struct Item: Codable, Hashable, Identifiable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var category: String // EventCategory raw value
        var location: String
        var isShift: Bool
        var isAllDay: Bool
    }

    var generatedAt: Date
    var items: [Item]          // next 7 days, sorted
    var weekGross: Double
    var weekNet: Double
    var weekHours: Double
    var safeToSpend: Double?
    var monthIncome: Double
    var monthSpent: Double

    static let placeholder = WidgetSnapshot(
        generatedAt: .now,
        items: [
            Item(id: "1", title: "COMP 7411 Lecture", start: .now.addingTimeInterval(3600),
                 end: .now.addingTimeInterval(7200), category: "university", location: "Hub Central",
                 isShift: false, isAllDay: false),
            Item(id: "2", title: "Woolworths · Proactive Services", start: .now.addingTimeInterval(4 * 3600),
                 end: .now.addingTimeInterval(9 * 3600), category: "woolworths", location: "Northgate",
                 isShift: true, isAllDay: false),
        ],
        weekGross: 612.4, weekNet: 560.4, weekHours: 18.5, safeToSpend: 214, monthIncome: 1840, monthSpent: 1320)

    static func load() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: AppGroup.snapshotURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    func save() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(self)
        try data.write(to: AppGroup.snapshotURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func upcoming(after date: Date) -> [Item] {
        items.filter { $0.end > date }
    }
}

enum CategoryStyle {
    static func color(_ raw: String) -> Color {
        switch raw {
        case "university": return .blue
        case "woolworths": return .green
        case "otherWork": return .orange
        case "personal": return .purple
        case "deadline": return .red
        default: return .gray
        }
    }

    static func symbol(_ raw: String) -> String {
        switch raw {
        case "university": return "graduationcap.fill"
        case "woolworths": return "cart.fill"
        case "otherWork": return "briefcase.fill"
        case "personal": return "person.fill"
        case "deadline": return "exclamationmark.circle.fill"
        default: return "calendar"
        }
    }
}
