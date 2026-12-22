import SwiftUI
import SwiftData

@main
struct LifeHubApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var lock = AppLock()
    @StateObject private var router = Router()
    @StateObject private var errors = ErrorCenter.shared
    private let container: ModelContainer?
    private let startupError: String?

    init() {
        do {
            container = try Persistence.makeContainer()
            startupError = nil
        } catch {
            container = nil
            startupError = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                RootView()
                    .environmentObject(lock)
                    .environmentObject(router)
                    .environmentObject(errors)
                    .modelContainer(container)
                    .onAppear {
                        let ctx = container.mainContext
                        Seeder.seedIfNeeded(ctx)
                        AppCoordinator.refresh(ctx)
                        Task {
                            // Ask once; iOS remembers the answer.
                            if AppSettings.notificationsEnabled { _ = await NotificationService.shared.requestPermission() }
                            await NotificationService.shared.reschedule(ctx)
                        }
                    }
                    .onChange(of: scenePhase) { _, phase in
                        switch phase {
                        case .background:
                            lock.lockIfEnabled()
                        case .active:
                            AppCoordinator.refresh(container.mainContext)
                            if lock.isLocked { Task { await lock.unlock() } }
                        default: break
                        }
                    }
                    .onOpenURL { router.handle($0) }
            } else {
                ContentUnavailableView("LifeHub couldn't open its data",
                                       systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(startupError ?? "Unknown error. Restart the app; if it keeps happening, restore a backup."))
            }
        }
    }
}

/// Which tab and which sheet are showing. Widgets deep-link through lifehub:// URLs.
@MainActor
final class Router: ObservableObject {
    enum Tab: Hashable { case home, calendar, work, money, settings }
    enum Sheet: Identifiable {
        case newEvent(Date?)
        case newShift(Date?)
        case prefilledShift(start: Date, end: Date, breakMinutes: Int)
        case newTransaction(Direction)
        case recordPay(amount: Decimal, category: MoneyCategory, payee: String)
        case payCheck
        case ask
        var id: String {
            switch self {
            case .newEvent: return "event"
            case .newShift, .prefilledShift: return "shift"
            case .newTransaction(let d): return "tx-\(d.rawValue)"
            case .recordPay: return "record-pay"
            case .payCheck: return "paycheck"
            case .ask: return "ask"
            }
        }
    }

    @Published var tab: Tab = .home
    @Published var sheet: Sheet?

    func handle(_ url: URL) {
        guard url.scheme == "lifehub" else { return }
        switch url.host {
        case "calendar": tab = .calendar
        case "work": tab = .work
        case "money": tab = .money
        case "add-shift": sheet = .newShift(nil)
        case "add-event": sheet = .newEvent(nil)
        case "add-expense": sheet = .newTransaction(.expense)
        case "ask": sheet = .ask
        default: tab = .home
        }
    }
}
