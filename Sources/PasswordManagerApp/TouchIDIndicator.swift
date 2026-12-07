import SwiftUI
import LocalAuthentication
import LocalAuthenticationEmbeddedUI

/// Embedded Touch ID indicator. While an `evaluatePolicy` call is running on `authContext`,
/// macOS shows the prompt inside this view instead of its standalone alert. The context is
/// fixed at creation, so callers recreate this view (via `.id(...)`) when they swap contexts.
struct TouchIDIndicator: NSViewRepresentable {
    let authContext: LAContext

    func makeNSView(context: Context) -> LAAuthenticationView {
        LAAuthenticationView(context: authContext, controlSize: .regular)
    }

    func updateNSView(_ nsView: LAAuthenticationView, context: Context) {}
}
