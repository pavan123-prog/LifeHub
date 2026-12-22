import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import UserNotifications

struct SettingsScreen: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var lock: AppLock
    @ObservedObject private var bridge = CalendarBridge.shared

    @AppStorage(AppSettings.Key.faceID, store: AppGroup.defaults) private var faceID = false
    @AppStorage(AppSettings.Key.notifications, store: AppGroup.defaults) private var notifications = true
    @AppStorage(AppSettings.Key.budgetAlerts, store: AppGroup.defaults) private var budgetAlerts = true
    @AppStorage(AppSettings.Key.appleCalendarSync, store: AppGroup.defaults) private var calendarSync = false
    @AppStorage(AppSettings.Key.defaultTravel, store: AppGroup.defaults) private var travel = 20

    @State private var exporting = false
    @State private var exportDoc: BackupDocument?
    @State private var importing = false
    @State private var pendingRestore: BackupFile?
    @State private var status: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Security") {
                    Toggle("Lock with \(lock.biometryName)", isOn: Binding(get: { faceID }, set: { new in
                        Task { if await lock.setEnabled(new) { faceID = new } }
                    }))
                    Text("Data is stored only on this iPhone and encrypted by iOS while the phone is locked.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("Reminders") {
                    Toggle("Notifications", isOn: $notifications)
                        .onChange(of: notifications) { _, on in
                            Task {
                                if on { _ = await NotificationService.shared.requestPermission() }
                                await NotificationService.shared.reschedule(context)
                            }
                        }
                    Toggle("Budget alerts", isOn: $budgetAlerts)
                    Stepper("Default travel time: \(travel) min", value: $travel, in: 0...120, step: 5)
                    Button("Send a test notification") { Task { await testNotification() } }
                }

                Section {
                    Toggle("Copy LifeHub events to Apple Calendar", isOn: $calendarSync)
                        .onChange(of: calendarSync) { _, on in
                            guard on else { return }
                            Task {
                                if await bridge.requestAccess() { await bridge.pushAll(context) } else { calendarSync = false }
                            }
                        }
                    NavigationLink("Import from Apple Calendar") { CalendarImportView() }
                } header: { Text("Apple Calendar") } footer: {
                    Text("Shifts, classes and deadlines you add here go into a calendar called LifeHub. Events you import stay where they are.")
                }

                Section("Work") {
                    NavigationLink("Employers & pay rules") { EmployersView() }
                    NavigationLink("Public holidays") { HolidaysView() }
                }

                Section {
                    Button { makeBackup() } label: { Label("Back up now", systemImage: "externaldrive.badge.plus") }
                    Button { importing = true } label: { Label("Restore from backup", systemImage: "arrow.counterclockwise") }
                    if let last = AppSettings.lastBackup {
                        Text("Last backup: \(last.formatted(date: .abbreviated, time: .shortened))").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                } header: { Text("Backup") } footer: {
                    Text("Saves everything to one file you can keep in iCloud Drive or Files. It contains your pay and spending, so keep it private.")
                }

                Section("About") {
                    LabeledContent("Tax tables", value: "ATO \(TaxEstimator.financialYear)")
                    LabeledContent("Super guarantee", value: "12%")
                    Text("Pay, tax and super figures are estimates to help you plan. Your payslip shows what you're paid, and your tax return decides the tax you owe. This isn't financial advice.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .json,
                          defaultFilename: "LifeHub backup \(Date().formatted(.iso8601.year().month().day()))") { result in
                switch result {
                case .success:
                    AppSettings.lastBackup = .now
                    status = "Backup saved."
                case .failure(let e):
                    status = "Backup failed: \(e.localizedDescription)"
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    pendingRestore = try BackupService.decode(Data(contentsOf: url))
                } catch {
                    status = "That file isn't a LifeHub backup: \(error.localizedDescription)"
                }
            }
            .confirmationDialog("Replace everything on this phone with the backup?",
                                isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                                titleVisibility: .visible, presenting: pendingRestore) { backup in
                Button("Restore backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened))", role: .destructive) {
                    do {
                        try BackupService.restore(backup, into: context)
                        status = "Restored \(backup.shifts.count) shifts, \(backup.events.count) events and \(backup.transactions.count) transactions."
                    } catch {
                        status = "Restore failed: \(error.localizedDescription)"
                    }
                }
            } message: { _ in
                Text("Your current data will be deleted. Back up first if you might need it.")
            }
        }
    }

    private func makeBackup() {
        do {
            exportDoc = BackupDocument(data: try BackupService.encode(BackupService.makeBackup(context)))
            exporting = true
        } catch {
            status = "Couldn't create the backup: \(error.localizedDescription)"
        }
    }

    private func testNotification() async {
        guard await NotificationService.shared.requestPermission() else {
            status = "Notifications are off for LifeHub in iOS Settings."
            return
        }
        let content = UNMutableNotificationContent()
        content.title = "LifeHub"
        content.body = "Notifications are working."
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "lifehub.test", content: content,
                                  trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)))
        status = "Test notification in 3 seconds. Lock your phone to see it."
    }
}

struct HolidaysView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PublicHoliday.date) private var holidays: [PublicHoliday]
    @State private var name = ""
    @State private var date = Date()
    @State private var partDay = false

    var body: some View {
        Form {
            Section {
                ForEach(holidays) { h in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(h.name)
                            Text(h.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()) + (h.fromMinute > 0 ? " · from 7pm" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(h.state).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { idx in
                    for i in idx { context.delete(holidays[i]) }
                    AppCoordinator.afterChange(context)
                }
            } header: { Text("South Australia") } footer: {
                Text("Loaded from SafeWork SA for Dec 2026 to Dec 2027. Add next year's dates when they're announced.")
            }
            Section("Add a holiday") {
                TextField("Name", text: $name)
                DatePicker("Date", selection: $date, displayedComponents: .date)
                Toggle("Part day (from 7pm)", isOn: $partDay)
                Button("Add") {
                    let noon = Calendar.app.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
                    context.insert(PublicHoliday(date: noon, name: name, fromMinute: partDay ? 19 * 60 : 0))
                    name = ""
                    AppCoordinator.afterChange(context)
                }
                .disabled(name.isEmpty)
            }
        }
        .navigationTitle("Public holidays")
    }
}
