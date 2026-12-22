import Foundation

/// Shared container used by the app and the widget extension.
/// The group identifier comes from Info.plist (AppGroupID), which XcodeGen fills from project.yml.
enum AppGroup {
    static var id: String {
        (Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String) ?? "group.com.example.lifehub"
    }

    static var containerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return url
        }
        // Falls back to the app's own folder (e.g. in previews or if the App Group isn't set up yet).
        let fallback = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }

    static var snapshotURL: URL { containerURL.appendingPathComponent("widget-snapshot.json") }
}
