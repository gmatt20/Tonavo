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
                contentRect: Self.initialFrame(),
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

    /// A generous fraction of the screen rather than a small fixed box — the
    /// home window should read as the app's real presence, not an
    /// afterthought panel. Still freely resizable from here.
    private static func initialFrame() -> NSRect {
        guard let visible = NSScreen.main?.visibleFrame else {
            return NSRect(x: 0, y: 0, width: 960, height: 720)
        }
        return NSRect(x: 0, y: 0, width: visible.width * 0.62, height: visible.height * 0.78)
    }
}
