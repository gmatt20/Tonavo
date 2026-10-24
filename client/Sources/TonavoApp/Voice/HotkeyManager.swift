import AppKit

/// Global toggle recording: double-press Right Option anywhere in macOS to
/// start, a single press while recording stops it. Once a session has
/// finished and the overlay is just sitting there showing its result, a
/// single press dismisses it instead of counting as the first half of a new
/// double-press — otherwise there'd be no quick way to clear it before
/// starting the next command. Requires Input Monitoring permission (System
/// Settings -> Privacy & Security -> Input Monitoring) since this is a
/// global key monitor.
///
/// Runs both a global and a local event monitor: `addGlobalMonitorForEvents`
/// only ever fires for *other* apps — AppKit documents it as never
/// delivering events meant for the monitoring app itself — so without the
/// local monitor too, the hotkey would silently stop working the moment
/// Tonavo's own window is frontmost.
final class HotkeyManager {
    var onRecordingStart: (() -> Void)?
    var onRecordingStop: (() -> Void)?
    var onDismiss: (@MainActor () -> Void)?
    /// Asked on every lone press: is there a finished overlay to dismiss
    /// right now? Owned by whoever tracks overlay state, since this manager
    /// only knows about key events.
    var canDismiss: (@MainActor () -> Bool)?

    private let pushToTalkKeyCode: UInt16 = 0x3D // Right Option
    private let doublePressWindow: TimeInterval = 0.4

    private var isRecording = false
    private var lastPressAt: Date?
    private var globalMonitor: Any?
    private var localMonitor: Any?

    func start() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
            return event // never swallowed: a modifier-flag change has nothing else listening for it
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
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

        // Both global and local NSEvent monitors always call their handler
        // on the main thread; assumeIsolated reflects that without forcing
        // an async hop that could blur the double-press timing window. The
        // closures are read into locals first so assumeIsolated's block
        // captures a Sendable @MainActor closure value, not `self`.
        let canDismiss = self.canDismiss
        let shouldDismiss = MainActor.assumeIsolated { canDismiss?() == true }
        if shouldDismiss {
            lastPressAt = nil
            let onDismiss = self.onDismiss
            MainActor.assumeIsolated { onDismiss?() }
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
}
