import AppKit
import Combine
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
    /// Fired when the user accepts a proposed plan — booking every ghost
    /// block as one unit is the caller's job.
    var onAcceptPlanRequested: (() -> Void)?
    /// Fired when the user taps Undo on a just-applied action — reversing
    /// it is the caller's job.
    var onUndoRequested: (() -> Void)?
    /// Fired when the user removes one block from a proposed plan.
    var onRemoveBlockRequested: ((ProposedBlockDTO) -> Void)?
    /// Fired when the user picks one of the offered openings — booking it
    /// is the caller's job.
    var onSlotSelected: ((CandidateSlotDTO) -> Void)?
    /// Fired when the user sends a typed request from the pop-up.
    var onSubmitTextRequested: ((String) -> Void)?
    /// Fired when the user clicks into the text field mid-listening — stopping
    /// the microphone without sending is the caller's job.
    var onBeginTypingRequested: (() -> Void)?
    /// The overlay's resting height — matches what `OverlayView` renders for
    /// a single-line reply. A fresh `show()` always starts here; a longer
    /// reply grows the window from there via `updateHeight`.
    private let defaultHeight: CGFloat = 100 + 2 * OverlayView.shadowInset
    /// Caps how far the panel grows — like Siri's result card, it makes room
    /// for real content without taking over the screen. Raised for the
    /// card layout: the header, a transcript card and a confirm row can all
    /// be on screen at once, and a conflict explanation runs several lines.
    /// Too low a cap clips the reply no matter what the text view allows.
    private let maxHeight: CGFloat = 420 + 2 * OverlayView.shadowInset
    private var window: NSWindow?
    private var resignObserver: (any NSObjectProtocol)?
    private var stateObserver: AnyCancellable?
    private let keys = PopupKeys()

    func show() {
        if window == nil {
            let hosting = NSHostingView(
                rootView: OverlayView(
                    model: model,
                    onDismiss: { [weak self] in self?.onDismissRequested?() },
                    onConfirm: { [weak self] in self?.onConfirmRequested?() },
                    onAcceptPlan: { [weak self] in self?.onAcceptPlanRequested?() },
                    onUndo: { [weak self] in self?.onUndoRequested?() },
                    onSelectSlot: { [weak self] slot in self?.onSlotSelected?(slot) },
                    onRemoveBlock: { [weak self] block in self?.onRemoveBlockRequested?(block) },
                    onSubmitText: { [weak self] text in self?.onSubmitTextRequested?(text) },
                    onBeginTyping: { [weak self] in self?.onBeginTypingRequested?() },
                    onHeightChange: { [weak self] height in self?.updateHeight(height) }
                )
            )
            let panel = OverlayPanel(
                contentRect: NSRect(x: 0, y: 0, width: OverlayView.contentWidth + 2 * OverlayView.shadowInset, height: defaultHeight),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            hosting.focusRingType = .none
            panel.contentView = hosting
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hasShadow = false
            panel.ignoresMouseEvents = false
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
            window = panel
            // @Published delivers the new value before it is stored, so the
            // keys are refreshed from the value, not from `model.state`.
            stateObserver = model.$state.sink { [weak self] state in
                MainActor.assumeIsolated {
                    self?.refreshKeys(for: state)
                    self?.announce(state)
                }
            }
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismissIfAbandonedCompose() }
            }
        } else {
            // Each new session starts compact again — it shouldn't inherit
            // the expanded height a previous long reply left behind.
            resetHeight()
        }
        positionNearTopCenter()
        window?.orderFrontRegardless()
        refreshKeys(for: model.state)
    }

    /// Opens the pop-up ready for a typed request, with the keyboard in its field.
    func showCompose() {
        model.draft = ""
        model.transcript = ""
        model.state = .compose
        model.inputFocusToken = UUID()
        show()
        window?.makeKey()
    }

    /// Clicking away from an empty, untouched compose box closes it, like Spotlight.
    private func dismissIfAbandonedCompose() {
        if model.state == .compose, model.draft.isEmpty { onDismissRequested?() }
    }

    func hide() {
        window?.orderOut(nil)
        keys.releaseAll()
    }

    /// Tells VoiceOver what the pop-up is doing. It is a floating panel the
    /// user never navigates into during a voice session, so without this a
    /// screen-reader user would hear nothing: not that Tonavo is listening,
    /// not the reply.
    private func announce(_ state: OverlayState) {
        let text: String?
        switch state {
        case .listening: text = "Listening"
        case .result(let summary, _): text = summary
        case .error(let message): text = message
        case .compose:
            text = overlayComposeCopy(hasContext: model.hasConversationContext, shortcutTitle: model.shortcut.title).title
        default: text = nil
        }
        guard let text, window?.isVisible == true || state == .compose else { return }
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
    }

    /// Esc closes the pop-up whenever it is showing. Return means "let me type"
    /// and is only claimed while Tonavo is listening — the one moment the
    /// pop-up is on screen and a keyboard way into the text field is needed.
    private func refreshKeys(for state: OverlayState) {
        guard window?.isVisible == true else { return keys.releaseAll() }
        let listening = state == .connecting || state == .listening
        keys.update(
            escape: { [weak self] in self?.onDismissRequested?() },
            type: listening ? { [weak self] in self?.typeFromKeyboard() } : nil
        )
    }

    /// Return while listening: stop the mic, then put the keyboard in the field.
    private func typeFromKeyboard() {
        onBeginTypingRequested?()
        model.inputFocusToken = UUID()
        window?.makeKey()
    }

    /// Grows (or shrinks) the real NSWindow to match the SwiftUI content's
    /// true rendered height, anchored at the top like Siri's expanding
    /// result card — the top edge stays put and the window grows downward,
    /// so it never drifts from where the user is already looking.
    private func updateHeight(_ contentHeight: CGFloat) {
        guard let window, contentHeight > 0 else { return }
        let target = min(max(contentHeight, defaultHeight), maxHeight)
        guard abs(target - window.frame.height) > 0.5 else { return }

        var frame = window.frame
        frame.origin.y -= target - frame.height
        frame.size.height = target
        window.setFrame(frame, display: true, animate: true)
    }

    private func resetHeight() {
        guard let window, window.frame.height != defaultHeight else { return }
        var frame = window.frame
        frame.origin.y += frame.height - defaultHeight
        frame.size.height = defaultHeight
        window.setFrame(frame, display: false)
    }

    private func positionNearTopCenter() {
        guard let window, let screen = NSScreen.main else { return }
        let x = screen.frame.midX - window.frame.width / 2
        let y = screen.frame.maxY - 140 + OverlayView.shadowInset
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
