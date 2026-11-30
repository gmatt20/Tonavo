import SwiftUI

/// Lets any view hand Tonavo a request in words — the same path as a typed or
/// spoken one — without the closure being passed down through every layer
/// between the window and the view that needs it.
struct CommandSubmitter: Sendable {
    var submit: @MainActor @Sendable (String) -> Void = { _ in }
}

private struct CommandSubmitterKey: EnvironmentKey {
    static let defaultValue = CommandSubmitter()
}

extension EnvironmentValues {
    var commandSubmitter: CommandSubmitter {
        get { self[CommandSubmitterKey.self] }
        set { self[CommandSubmitterKey.self] = newValue }
    }
}
