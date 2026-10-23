import AppKit
import SwiftUI

/// Tonavo's home window: a normal titled, closable window (unlike the
/// borderless push-to-talk overlay), showing sign-in status and history.
@MainActor
final class MainWindowController {
    private let appState: AppState
    private let onSignIn: () -> Void
    private var window: NSWindow?

    init(appState: AppState, onSignIn: @escaping () -> Void) {
        self.appState = appState
        self.onSignIn = onSignIn
    }

    func show() {
        if window == nil {
            let hosting = NSHostingView(rootView: DashboardView(appState: appState, onSignIn: onSignIn))
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.title = "Tonavo"
            win.contentView = hosting
            win.center()
            window = win
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    var hasVisibleWindow: Bool {
        window?.isVisible ?? false
    }
}
