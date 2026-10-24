import CoreGraphics

/// Input Monitoring supports read-only event taps inside App Sandbox.
/// Accessibility's trust prompt is not the sandboxed app's request path.
@MainActor
enum HotkeyAccess {
    static var isGranted: Bool { CGPreflightListenEventAccess() }

    static func request() {
        _ = CGRequestListenEventAccess()
    }
}
