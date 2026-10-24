import AppKit

/// A sandbox-compatible, read-only event tap. It observes modifier changes
/// only; ordinary keystrokes are neither requested nor read. Foreground
/// events stay with HotkeyManager's local NSEvent monitor to avoid duplicates.
@MainActor
final class GlobalModifierMonitor {
    private let onEvent: (NSEvent) -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    init(onEvent: @escaping (NSEvent) -> Void) {
        self.onEvent = onEvent
    }

    func start() {
        guard tap == nil, HotkeyAccess.isGranted else { return }
        let mask = CGEventMask(1) << CGEventType.flagsChanged.rawValue
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask,
            callback: { @Sendable proxy, type, event, context in
                GlobalModifierMonitor.receive(proxy: proxy, type: type, event: event, context: context)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    isolated deinit {
        stop()
    }

    // The C callback itself has no inherited actor isolation. Its source is
    // installed exclusively on the main run loop; only there do we enter
    // MainActor and access the monitor. Teardown removes that source before
    // the unretained context can outlive this object.
    private nonisolated static func receive(
        proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, context: UnsafeMutableRawPointer?
    ) -> Unmanaged<CGEvent>? {
        if let context {
            // These C-owned values are borrowed synchronously on the main
            // run loop. Neither is retained by an async task or crosses a
            // thread; Swift cannot infer that guarantee from the C callback.
            nonisolated(unsafe) let callbackContext = context
            nonisolated(unsafe) let callbackEvent = event
            MainActor.assumeIsolated {
                let monitor = Unmanaged<GlobalModifierMonitor>.fromOpaque(callbackContext).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = monitor.tap, HotkeyAccess.isGranted {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                } else if type == .flagsChanged, !NSApp.isActive, let event = NSEvent(cgEvent: callbackEvent) {
                    monitor.onEvent(event)
                }
            }
        }
        return Unmanaged.passUnretained(event)
    }
}
