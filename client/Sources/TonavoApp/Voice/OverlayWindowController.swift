import AppKit
import SwiftUI

/// Small borderless, floating, click-through-ish overlay shown near the top of
/// the screen while a push-to-talk session is active.
@MainActor
final class OverlayWindowController {
    let model = OverlayModel()
    /// Fired when the user dismisses the overlay from its own close button —
    /// the window only knows how to hide itself; cancelling any in-flight
    /// session/audio/speech is the caller's job.
    var onDismissRequested: (() -> Void)?
    /// Fired when the user taps Confirm on a pending destructive/ambiguous
    /// action — actually applying it is the caller's job.
    var onConfirmRequested: (() -> Void)?
    private var window: NSWindow?

    func show() {
        if window == nil {
            let hosting = NSHostingView(
                rootView: OverlayView(
                    model: model,
                    onDismiss: { [weak self] in self?.onDismissRequested?() },
                    onConfirm: { [weak self] in self?.onConfirmRequested?() }
                )
            )
            let panel = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 96),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.contentView = hosting
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hasShadow = true
            panel.ignoresMouseEvents = false
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
            window = panel
        }
        positionNearTopCenter()
        window?.orderFrontRegardless()
    }

    func hide() {
        window?.orderOut(nil)
    }

    private func positionNearTopCenter() {
        guard let window, let screen = NSScreen.main else { return }
        let x = screen.frame.midX - window.frame.width / 2
        let y = screen.frame.maxY - 140
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
