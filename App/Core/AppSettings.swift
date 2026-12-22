import Foundation
import SwiftUI

/// Settings stored in the shared App Group defaults (so widgets can read them too).
enum AppSettings {
    enum Key {
        static let faceID = "settings.faceID"
        static let appleCalendarSync = "settings.appleCalendarSync"
        static let appleCalendarID = "settings.appleCalendarID"
        static let defaultTravel = "settings.defaultTravelMinutes"
        static let notifications = "settings.notifications"
        static let budgetAlerts = "settings.budgetAlerts"
        static let state = "settings.state"
        static let lastBackup = "settings.lastBackup"
    }

    static var defaults: UserDefaults { AppGroup.defaults }

    static var faceIDEnabled: Bool {
        get { defaults.bool(forKey: Key.faceID) }
        set { defaults.set(newValue, forKey: Key.faceID) }
    }
    static var appleCalendarSync: Bool {
        get { defaults.bool(forKey: Key.appleCalendarSync) }
        set { defaults.set(newValue, forKey: Key.appleCalendarSync) }
    }
    static var appleCalendarID: String? {
        get { defaults.string(forKey: Key.appleCalendarID) }
        set { defaults.set(newValue, forKey: Key.appleCalendarID) }
    }
    static var defaultTravelMinutes: Int {
        get { defaults.object(forKey: Key.defaultTravel) as? Int ?? 20 }
        set { defaults.set(newValue, forKey: Key.defaultTravel) }
    }
    static var notificationsEnabled: Bool {
        get { defaults.object(forKey: Key.notifications) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.notifications) }
    }
    static var budgetAlertsEnabled: Bool {
        get { defaults.object(forKey: Key.budgetAlerts) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.budgetAlerts) }
    }
    static var lastBackup: Date? {
        get { defaults.object(forKey: Key.lastBackup) as? Date }
        set { defaults.set(newValue, forKey: Key.lastBackup) }
    }
}

/// Collects errors from services so the UI can show them instead of failing silently.
@MainActor
final class ErrorCenter: ObservableObject {
    static let shared = ErrorCenter()
    @Published var message: String?

    func report(_ text: String) {
        message = text
    }
}
