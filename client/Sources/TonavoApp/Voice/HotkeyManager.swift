import AppKit

/// Global push-to-talk gesture on Right Option:
/// - idle: double-press to start listening.
/// - listening: a single press stops and sends what was said.
/// - working (processing), the reply is actively being spoken aloud, or a
///   finished result is already showing: a single press continues the
///   exchange — cancel-and-restart while working or speaking (barge-in,
///   like interrupting a phone call), "speak again" once a result is just
///   sitting there quietly; a double press exits/dismisses the overlay
///   outright, from any of these.
///
///   These states all share one disambiguation path on purpose. A lone
///   press can't act immediately — it has to wait out the window in case a
///   second press arrives to upgrade it to "exit" instead — and a reply
///   can flip from working to speaking to result mid-gesture, so a
///   double-press-to-exit where the first tap happens to land during one of
///   them must behave exactly like one that lands during another, or
///   "press twice to close" becomes a race that only sometimes works. See
///   `handleContinuablePress`.
///
/// Requires Input Monitoring permission (System Settings -> Privacy &
/// Security -> Input Monitoring) since this is a global key monitor.
///
/// Runs both a global and a local event monitor: `addGlobalMonitorForEvents`
/// only ever fires for *other* apps — AppKit documents it as never
/// delivering events meant for the monitoring app itself — so without the
/// local monitor too, the hotkey would silently stop working the moment
/// Tonavo's own window is frontmost.
@MainActor
final class HotkeyManager {
    var onRecordingStart: (() -> Void)?
    var onRecordingStop: (() -> Void)?
    var onDismiss: (() -> Void)?
    /// Fired once a press resolves to "continue" while the server was still
    /// processing the last command — cancel it and start fresh, distinct
    /// from `onDismiss` (which closes the overlay rather than reopening
    /// the mic) and from `onRecordingStart` (the other "continue" outcome,
    /// used once a result is already showing).
    var onCancelAndRestart: (() -> Void)?
    /// Asked on every lone press while idle: is the overlay currently
    /// showing a finished result/error that a press should act on instead
    /// of starting a fresh double-press count? Owned by whoever tracks
    /// overlay state, since this manager only knows about key events.
    var isShowingResult: (() -> Bool)?
    /// Asked on every lone press while idle: is there something active
    /// right now that a continuing press should cancel first — the server
    /// still processing a just-sent command, or the reply actively being
    /// spoken aloud — rather than just layering a fresh recording on top of
    /// it? Treated the same as `isShowingResult` for double-press purposes,
    /// but routes the single-press "continue" outcome through
    /// `onCancelAndRestart` instead of `onRecordingStart` — see the
    /// type-level doc comment.
    var shouldCancelAndRestart: (() -> Bool)?

    private let pushToTalkKeyCode: UInt16 = 0x3D // Right Option
    private let doublePressWindow: TimeInterval = 0.4
    /// The window for the *second* press of "press again to close" — kept
    /// separate from, and longer than, `doublePressWindow`. Starting fresh
    /// is a quick reflexive double-tap; deciding to close mid-conversation
    /// isn't, and 0.4s was too tight to land deliberately.
    private let continueWindow: TimeInterval = 1.4

    private var isRecording = false
    private var lastPressAt: Date?
    private var pendingContinue: Task<Void, Never>?
    private var globalMonitor: Any?
    private var localMonitor: Any?

    func start() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            // Both monitor kinds always call their handler on the main
            // thread; assumeIsolated reflects that without an async hop
            // that would blur the double-press timing window.
            MainActor.assumeIsolated { self?.handle(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event // never swallowed: a modifier-flag change has nothing else listening for it
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        pendingContinue?.cancel()
        pendingContinue = nil
    }

    /// Capture can end independently of a key press, for example when an
    /// external microphone disconnects. The next press should allow a retry.
    func resetRecording() {
        isRecording = false
        lastPressAt = nil
        pendingContinue?.cancel()
        pendingContinue = nil
    }

    private func handle(_ event: NSEvent) {
        guard event.keyCode == pushToTalkKeyCode else { return }
        // flagsChanged fires on both key-down and key-up for a modifier;
        // only the down edge counts as "a press" for this toggle gesture.
        guard event.modifierFlags.contains(.option) else { return }

        if isRecording {
            isRecording = false
            lastPressAt = nil
            onRecordingStop?()
            return
        }

        let shouldCancel = shouldCancelAndRestart?() == true
        if shouldCancel || isShowingResult?() == true {
            handleContinuablePress(shouldCancelAndRestart: shouldCancel)
            return
        }

        let now = Date()
        if let lastPressAt, now.timeIntervalSince(lastPressAt) <= doublePressWindow {
            isRecording = true
            self.lastPressAt = nil
            onRecordingStart?()
        } else {
            lastPressAt = now
        }
    }

    /// While working, speaking, or showing a result, a single press should
    /// continue the exchange and a double press should dismiss — the
    /// opposite weighting from starting fresh. So a lone press can't act
    /// immediately: it waits out the window in case a second press arrives
    /// to upgrade it to a dismiss instead. `shouldCancelAndRestart` picks
    /// which "continue" action fires if no second press shows up.
    private func handleContinuablePress(shouldCancelAndRestart: Bool) {
        if pendingContinue != nil {
            // Second press within the window: cancel the pending continue
            // action and exit instead.
            pendingContinue?.cancel()
            pendingContinue = nil
            onDismiss?()
            return
        }

        pendingContinue = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(self.continueWindow * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self.pendingContinue = nil
            self.isRecording = true
            if shouldCancelAndRestart {
                self.onCancelAndRestart?()
            } else {
                self.onRecordingStart?()
            }
        }
    }
}
