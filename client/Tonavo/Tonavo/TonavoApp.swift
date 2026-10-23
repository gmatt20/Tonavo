import TonavoApp

/// Thin entry point. All real app logic lives in the TonavoApp library
/// target (see AppBootstrap.swift) — this target exists only to give
/// Xcode's icon compiler a real .app to target for Tonavo.icon, which a
/// bare SwiftPM executable can't provide.
@main
struct TonavoAppEntryPoint {
    @MainActor
    static func main() {
        TonavoAppBootstrap.run()
    }
}
