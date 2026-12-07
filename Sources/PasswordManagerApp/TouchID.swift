import Foundation
import LocalAuthentication

/// A pure biometric gate — no keychain storage involved. `AppState` keeps the master password
/// cached in memory after an auto-lock (see `AppState.canUnlockWithTouchID`); this just confirms
/// it's really the vault's owner asking for it back before `openCachedVault()` hands it over.
enum TouchID {
    static var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    enum TouchIDError: LocalizedError {
        /// The user actually dismissed the prompt (tapped Cancel, or chose "Enter Password").
        case userCanceled
        /// The OS canceled the request for reasons unrelated to the user — most commonly because
        /// this app's window wasn't fully key/frontmost yet right as the screen itself unlocked.
        /// Worth retrying a few times instead of falling back immediately.
        case systemCanceled
        /// The Mac's own screen is still locked, so no app (including this one) can show any UI
        /// yet — the user hasn't logged back into macOS. Not an error to surface; just wait for
        /// `AppState.didBecomeActiveTick` to fire once they actually do, then try again.
        case screenNotYetInteractive
        /// `isAppActive` reported the app lost focus partway through — the user switched away
        /// before the prompt resolved. Not an error either; just stop instead of continuing to
        /// retry (and potentially popping the system Touch ID sheet) over whatever they switched
        /// to.
        case appNoLongerActive
        var errorDescription: String? {
            switch self {
            case .userCanceled, .screenNotYetInteractive, .appNoLongerActive: return nil
            case .systemCanceled: return "Touch ID couldn't be reached right now. Try again, or use your password."
            }
        }
    }

    /// Retries through `systemCancel` (a timing race, not a real dismissal — see
    /// `TouchIDError.systemCanceled`) so the prompt stays live across that race the same way
    /// Apple's own Passwords app does, instead of bailing out on the first spurious cancellation.
    /// The caller supplies the `LAContext` so it can be the same one attached to an embedded
    /// `TouchIDIndicator`, which makes macOS render the prompt inline instead of as a modal.
    ///
    /// `isAppActive` is checked before each attempt so a retry loop started while the app was
    /// frontmost stops cleanly if the user switches away mid-retry, rather than firing a prompt
    /// on top of whatever they switched to.
    @MainActor
    static func authenticate(
        context: LAContext,
        reason: String,
        maxAttempts: Int = 8,
        isAppActive: @escaping @MainActor () -> Bool
    ) async throws {
        for attempt in 1...maxAttempts {
            guard isAppActive() else { throw TouchIDError.appNoLongerActive }
            do {
                _ = try await context.evaluatePolicy(
                    .deviceOwnerAuthenticationWithBiometrics,
                    localizedReason: reason
                )
                return
            } catch let error as LAError {
                switch error.code {
                case .userCancel, .appCancel:
                    throw TouchIDError.userCanceled
                case .notInteractive:
                    throw TouchIDError.screenNotYetInteractive
                case .systemCancel:
                    if attempt == maxAttempts { throw TouchIDError.systemCanceled }
                    try? await Task.sleep(nanoseconds: 400_000_000)
                default:
                    throw error
                }
            }
        }
    }
}
