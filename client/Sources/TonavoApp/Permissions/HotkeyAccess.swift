// The legacy C header exports its read-only prompt key as a mutable global.
@preconcurrency import ApplicationServices

/// Check existing global-input access before asking for Accessibility trust.
/// The current NSEvent implementation never requests Input Monitoring.
@MainActor
enum HotkeyAccess {
    static var isGranted: Bool {
        AXIsProcessTrusted() || CGPreflightListenEventAccess()
    }

    static func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}
