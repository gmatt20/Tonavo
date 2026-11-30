import SwiftUI

/// Lets a view book a block of time the user shaped by hand — a title and a
/// span — without the closure being passed down through every layer between
/// the window and the grid that needs it.
struct BlockCreator: Sendable {
    var create: @MainActor @Sendable (_ title: String, _ interval: DateInterval) -> Void = { _, _ in }
}

private struct BlockCreatorKey: EnvironmentKey {
    static let defaultValue = BlockCreator()
}

extension EnvironmentValues {
    var blockCreator: BlockCreator {
        get { self[BlockCreatorKey.self] }
        set { self[BlockCreatorKey.self] = newValue }
    }
}
