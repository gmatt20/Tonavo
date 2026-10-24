import AppKit

/// Global push-to-talk gesture on Right Option:
/// - idle: double-press to start listening.
/// - listening: a single press stops and sends what was said.
/// - working (server processing the just-sent command): a single press
///   cancels that request and immediately starts listening again — "never
///   mind, let me try that again," not "close this." Nothing else
///   meaningful happens on a press here, so this needs no disambiguation.
/// - showing a finished result: a single press resumes talking ("speak
///   again," reusing the same overlay); a double press exits/dismisses it.
///   This one needs real disambiguation — a lone press can't fire
///   immediately, since a second one arriving just after it should upgrade
///   it to "exit" instead. See `handlePressWhileShowingResult`.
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
    /// Fired by a press while the server is still processing the last
    /// command — cancel it and start fresh, distinct from `onDismiss`
    /// (which closes the overlay rather than reopening the mic).
    var onCancelAndRestart: (() -> Void)?
    /// Asked on every lone press while idle: is the overlay currently
    /// showing a finished result/error that a press should act on instead
    /// of starting a fresh double-press count? Owned by whoever tracks
    /// overlay state, since this manager only knows about key events.
    var isShowingResult: (() -> Bool)?
    /// Asked on every lone press while idle: is the server still processing
    /// a just-sent command? A press here cancels it and restarts.
    var isWorking: (() -> Bool)?

    private let pushToTalkKeyCode: UInt16 = 0x3D // Right Option
    private let doublePressWindow: TimeInterval = 0.4

    private var isRecording = false
    private var lastPressAt: Date?
    private var pendingSpeakAgain: Task<Void, Never>?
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
        pendingSpeakAgain?.cancel()
        pendingSpeakAgain = nil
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

        if isShowingResult?() == true {
            handlePressWhileShowingResult()
            return
        }

        if isWorking?() == true {
            // Mirrors the idle double-press branch below: onCancelAndRestart
            // starts a fresh recording under the hood, so isRecording must
            // flip true here too. Otherwise the next press doesn't register
            // as "stop this recording" — it falls through to idle logic and
            // can fire a second onRecordingStart without ever stopping the
            // first, which crashes AVAudioEngine (two taps on one input).
            isRecording = true
            lastPressAt = nil
            onCancelAndRestart?()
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

    /// With a finished result on screen, a single press should resume
    /// talking and a double press should dismiss — the opposite weighting
    /// from starting fresh. So a lone press can't act immediately: it waits
    /// out the window in case a second press arrives to upgrade it to a
    /// dismiss instead.
    private func handlePressWhileShowingResult() {
        if pendingSpeakAgain != nil {
            // Second press within the window: cancel the pending "speak
            // again" and exit instead.
            pendingSpeakAgain?.cancel()
            pendingSpeakAgain = nil
            onDismiss?()
            return
        }

        pendingSpeakAgain = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(self.doublePressWindow * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self.pendingSpeakAgain = nil
            self.isRecording = true
            self.onRecordingStart?()
        }
    }
}
