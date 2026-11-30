import AppKit

/// Global push-to-talk gesture on the voice shortcut:
/// - idle: double-press to open and start listening.
/// - listening: a single press stops and sends what was said.
/// - paused (the mic off with the pop-up open), thinking, speaking, or a
///   finished result showing: a single press acts
///   at once — it interrupts Tonavo (cutting off its work or its voice, like
///   barging in on a phone call) and starts listening again.
/// - closing the pop-up is Esc's job (see `PopupKeys`), not the shortcut's.
///
/// Uses Input Monitoring for a read-only global modifier event tap.
/// Foreground modifier events are handled by a local NSEvent monitor.
///
/// The global tap ignores foreground events, leaving those to the local
/// monitor. Neither path consumes events or reads ordinary keystrokes.
@MainActor
final class HotkeyManager {
    var onRecordingStart: (() -> Void)?
    var onRecordingStop: (() -> Void)?
    /// Fired when a press interrupts the server still processing, or Tonavo's
    /// spoken reply — cancel it and start listening, distinct from
    /// `onRecordingStart` (used once a result is already showing).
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

    var isRecordingShortcut: (() -> Bool)?
    var onExistingShortcutRecorded: (() -> Void)?
    private var shortcut: VoiceShortcut = .rightOption
    private var registration: RegisteredHotkey?

    func configure(shortcut: VoiceShortcut) throws {
        guard self.shortcut != shortcut else { return }
        let replacement: RegisteredHotkey?
        if case .combination(let combination) = shortcut {
            replacement = try RegisteredHotkey(combination) { [weak self] in
                guard let self else { return }
                if self.isRecordingShortcut?() == true {
                    self.onExistingShortcutRecorded?()
                } else {
                    self.handlePress(singlePress: true)
                }
            }
        } else {
            replacement = nil
        }
        registration?.stop()
        registration = replacement
        resetRecording()
        self.shortcut = shortcut
        if shortcut.requiresDoublePress { globalMonitor.start() } else { globalMonitor.stop() }
    }
    private let doublePressWindow: TimeInterval = 0.4
    /// Overridable so the gesture timing can be tested without waiting.
    var now: () -> Date = { Date() }

    private var isRecording = false
    private var lastPressAt: Date?
    private lazy var globalMonitor = GlobalModifierMonitor { [weak self] event in
        self?.handle(event)
    }
    private var localMonitor: Any?

    func start() {
        // Idempotent: returning from System Settings can install the missing
        // global monitor while keeping the foreground shortcut alive.
        if shortcut.requiresDoublePress { globalMonitor.start() }
        if localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
                return event
            }
        }
    }

    func stop() {
        globalMonitor.stop()
        registration?.stop()
        registration = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
    }

    /// Capture can end independently of a key press, for example when an
    /// external microphone disconnects. The next press should allow a retry.
    func resetRecording() {
        isRecording = false
        lastPressAt = nil
    }

    private func handle(_ event: NSEvent) {
        guard shortcut.isPress(keyCode: event.keyCode, flags: event.modifierFlags.rawValue) else { return }
        handlePress(singlePress: false)
    }

    func handlePress(singlePress: Bool) {
        guard isRecordingShortcut?() != true else { return }
        if isRecording {
            isRecording = false
            lastPressAt = nil
            onRecordingStop?()
            return
        }

        let shouldCancel = shouldCancelAndRestart?() == true
        if shouldCancel || isShowingResult?() == true {
            isRecording = true
            if shouldCancel { onCancelAndRestart?() } else { onRecordingStart?() }
            return
        }

        if singlePress {
            isRecording = true
            onRecordingStart?()
            return
        }
        let pressedAt = now()
        if let lastPressAt, pressedAt.timeIntervalSince(lastPressAt) <= doublePressWindow {
            isRecording = true
            self.lastPressAt = nil
            onRecordingStart?()
        } else {
            lastPressAt = pressedAt
        }
    }
}
