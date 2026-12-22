import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Live Activity shown on the Lock Screen and in the Dynamic Island while a shift is on.
struct ShiftActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var end: Date
        var estimatedPay: Double
        var breakMinutes: Int
    }

    var employerName: String
    var department: String
}
#endif
