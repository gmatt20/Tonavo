import AppKit
import SwiftUI

/// A dedicated setup window, so the first launch never opens the dashboard
/// underneath onboarding. Closing it preserves progress and keeps the app alive.
@MainActor
final class OnboardingWindowController {
    private let onContinue: () -> Void
    private var window: NSWindow?

    init(onContinue: @escaping () -> Void) {
        self.onContinue = onContinue
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 700),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Welcome to Tonavo"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.contentMinSize = NSSize(width: 540, height: 500)
            window.contentView = NSHostingView(rootView: OnboardingWelcomeView(onContinue: onContinue))
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hide() {
        window?.orderOut(nil)
    }
}
