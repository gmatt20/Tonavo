import AppKit

/// Global push-to-talk: hold the Right Option key anywhere in macOS to talk,
/// release to send. Requires Input Monitoring permission (System Settings ->
/// Privacy & Security -> Input Monitoring) since this is a global key monitor.
final class HotkeyManager {
    var onPressStart: (() -> Void)?
    var onPressEnd: (() -> Void)?

    private let pushToTalkKeyCode: UInt16 = 0x3D // Right Option
    private var isHeld = false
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
        let pressed = event.modifierFlags.contains(.option)
        if pressed && !isHeld {
            isHeld = true
            onPressStart?()
        } else if !pressed && isHeld {
            isHeld = false
            onPressEnd?()
        }
    }
}
