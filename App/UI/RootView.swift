import SwiftUI
import SwiftData

struct RootView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var lock: AppLock
    @EnvironmentObject private var errors: ErrorCenter

    var body: some View {
        TabView(selection: $router.tab) {
            DashboardView()
                .tabItem { Label("Home", systemImage: "square.grid.2x2.fill") }
                .tag(Router.Tab.home)
            CalendarScreen()
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag(Router.Tab.calendar)
            WorkScreen()
                .tabItem { Label("Work", systemImage: "cart.fill") }
                .tag(Router.Tab.work)
            MoneyScreen()
                .tabItem { Label("Money", systemImage: "dollarsign.circle.fill") }
                .tag(Router.Tab.money)
            SettingsScreen()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(Router.Tab.settings)
        }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .newEvent(let date): EventFormView(event: nil, defaultDate: date)
            case .newShift(let date): ShiftFormView(shift: nil, defaultDate: date)
            case .prefilledShift(let start, let end, let breakMinutes):
                ShiftFormView(shift: nil, defaultDate: start, prefill: (start, end, breakMinutes))
            case .newTransaction(let direction): TransactionFormView(transaction: nil, direction: direction)
            case .recordPay(let amount, let category, let payee):
                TransactionFormView(transaction: nil, direction: .income, prefill: (amount, category, payee))
            case .payCheck: PayCheckView()
            case .ask: AssistantView()
            }
        }
        .overlay {
            if lock.isLocked { LockScreen() }
        }
        .alert("Something went wrong", isPresented: Binding(get: { errors.message != nil }, set: { if !$0 { errors.message = nil } })) {
            Button("OK", role: .cancel) { errors.message = nil }
        } message: {
            Text(errors.message ?? "")
        }
    }
}

struct LockScreen: View {
    @EnvironmentObject private var lock: AppLock

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.secondary)
                Text("LifeHub is locked").font(.title3.weight(.semibold))
                if let e = lock.lastError { Text(e).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("Unlock with \(lock.biometryName)", systemImage: "faceid")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .task { await lock.unlock() }
    }
}

/// The + menu used in every tab's toolbar.
struct QuickAddMenu: View {
    @EnvironmentObject private var router: Router
    var body: some View {
        Menu {
            Button { router.sheet = .newShift(nil) } label: { Label("Shift", systemImage: "cart") }
            Button { router.sheet = .newEvent(nil) } label: { Label("Event", systemImage: "calendar.badge.plus") }
            Button { router.sheet = .newTransaction(.expense) } label: { Label("Expense", systemImage: "minus.circle") }
            Button { router.sheet = .newTransaction(.income) } label: { Label("Income", systemImage: "plus.circle") }
            Divider()
            Button { router.sheet = .payCheck } label: { Label("Should I take this shift?", systemImage: "questionmark.circle") }
            Button { router.sheet = .ask } label: { Label("Ask LifeHub", systemImage: "sparkles") }
            Button { router.tab = .work } label: { Label("Employers & pay rules", systemImage: "person.crop.rectangle.stack") }
        } label: {
            Image(systemName: "plus.circle.fill").font(.title3)
        }
        .accessibilityLabel("Add")
    }
}
