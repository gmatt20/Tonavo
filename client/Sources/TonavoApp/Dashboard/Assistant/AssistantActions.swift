import SwiftUI

/// What the side panel can ask the app to do. Each is the same action the
/// pill already uses, so a change made from either place behaves the same.
struct AssistantActions: Sendable {
    var submit: @MainActor @Sendable (String) -> Void = { _ in }
    var confirm: @MainActor @Sendable () -> Void = {}
    /// Applies suggestions: the ones given, or all of the latest when nil.
    var apply: @MainActor @Sendable ([ValidatedActionDTO]?) -> Void = { _ in }
    var acceptPlan: @MainActor @Sendable () -> Void = {}
    var removePlanBlock: @MainActor @Sendable (ProposedBlockDTO) -> Void = { _ in }
    var pickOpening: @MainActor @Sendable (CandidateSlotDTO) -> Void = { _ in }
    /// Undoes (or redoes) a request's changes, by its Journal entry.
    var undo: @MainActor @Sendable (UUID) -> Void = { _ in }
}

private struct AssistantActionsKey: EnvironmentKey {
    static let defaultValue = AssistantActions()
}

extension EnvironmentValues {
    var assistantActions: AssistantActions {
        get { self[AssistantActionsKey.self] }
        set { self[AssistantActionsKey.self] = newValue }
    }
}
