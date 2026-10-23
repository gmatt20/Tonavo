import AppKit

/// Entry point called by the thin Xcode App target's @main struct. TonavoApp
/// itself is a library target now (not executable) — a real App target is
/// what gives Xcode's icon compiler something to target for Tonavo.icon.
@MainActor
public enum TonavoAppBootstrap {
    public static func run() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
