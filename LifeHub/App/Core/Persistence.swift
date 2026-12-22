import Foundation
import SwiftData

enum Persistence {
    /// The on-device store, kept in the App Group folder with file protection.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(AppSchema.models)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            let folder = AppGroup.containerURL.appendingPathComponent("Store", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            config = ModelConfiguration(schema: schema, url: folder.appendingPathComponent("LifeHub.store"))
        }
        return try ModelContainer(for: schema, configurations: [config])
    }
}

enum Seeder {
    static let key = "seeded.v1"

    /// First-launch data: your Woolworths job, SA public holidays and an everyday account.
    @MainActor
    static func seedIfNeeded(_ context: ModelContext) {
        let defaults = AppGroup.defaults
        guard !defaults.bool(forKey: key) else { return }

        let existing = (try? context.fetchCount(FetchDescriptor<Employer>())) ?? 0
        if existing == 0 {
            let woolies = Employer(name: "Woolworths", isWoolworths: true, type: .casual,
                                   classification: "Store Team Member Level 1",
                                   baseRate: Decimal(string: "28.26")!, ruleSet: PayRulePresets.woolworthsEA2024,
                                   taxScale: .taxFreeThreshold, payCycle: .weekly, category: .woolworths)
            woolies.defaultDepartment = "Proactive Services"
            context.insert(woolies)
        }

        let holidayCount = (try? context.fetchCount(FetchDescriptor<PublicHoliday>())) ?? 0
        if holidayCount == 0 {
            for h in PublicHolidaySeed.inputs() {
                context.insert(PublicHoliday(date: h.date, name: h.name, fromMinute: h.fromMinute))
            }
        }

        let accountCount = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
        if accountCount == 0 {
            context.insert(Account(name: "Everyday", type: .everyday, openingBalance: 0))
            context.insert(Account(name: "Savings", type: .savings, openingBalance: 0))
            context.insert(SavingsGoal(name: "Emergency fund", target: 0, isEmergencyFund: true))
        }

        try? context.save()
        defaults.set(true, forKey: key)
    }
}

extension ModelContext {
    func all<T: PersistentModel>(_ type: T.Type) -> [T] {
        (try? fetch(FetchDescriptor<T>())) ?? []
    }

    func holidayInputs() -> [HolidayInput] { all(PublicHoliday.self).map(\.input) }
}
