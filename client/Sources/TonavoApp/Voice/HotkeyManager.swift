import AppKit

/// Global toggle recording: double-press Right Option anywhere in macOS to
/// start, a single press while recording stops it. Requires Input Monitoring
/// permission (System Settings -> Privacy & Security -> Input Monitoring)
/// since this is a global key monitor.
final class HotkeyManager {
    var onRecordingStart: (() -> Void)?
    var onRecordingStop: (() -> Void)?

    private let pushToTalkKeyCode: UInt16 = 0x3D // Right Option
    private let doublePressWindow: TimeInterval = 0.4

    private var isRecording = false
    private var lastPressAt: Date?
    private var monitor: Any?

    func start() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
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
