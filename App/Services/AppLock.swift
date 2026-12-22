import Foundation
import LocalAuthentication
import SwiftUI

/// Face ID / passcode lock. Locks whenever the app leaves the foreground.
@MainActor
final class AppLock: ObservableObject {
    @Published private(set) var isLocked: Bool
    @Published var lastError: String?

    init() {
        isLocked = AppSettings.faceIDEnabled
    }

    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }

    func lockIfEnabled() {
        if AppSettings.faceIDEnabled { isLocked = true }
    }

    /// Face ID first, falls back to the device passcode.
    func unlock() async {
        guard AppSettings.faceIDEnabled else { isLocked = false; return }
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Use Passcode"
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode set on the device: nothing to protect with, so don't lock the user out.
            lastError = "Set a device passcode to use the app lock."
            isLocked = false
            return
        }
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock LifeHub")
            isLocked = !ok
            lastError = nil
        } catch {
            lastError = (error as? LAError)?.code == .userCancel ? nil : error.localizedDescription
        }
    }

    /// Turning the lock on requires a successful check first.
    func setEnabled(_ enabled: Bool) async -> Bool {
        if !enabled { AppSettings.faceIDEnabled = false; isLocked = false; return true }
        let ctx = LAContext()
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Turn on the app lock")
            if ok { AppSettings.faceIDEnabled = true }
            return ok
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }
}
