@testable import TonavoApp

/// Mutable permission fixture isolated to the same actor as its callbacks.
@MainActor
final class PermissionTestState {
    var hotkeyGranted = false
}
