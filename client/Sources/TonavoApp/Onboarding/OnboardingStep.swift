import Foundation

/// Stable persisted names so setup can resume as new screens are introduced.
/// Completion is separate from visiting the final screen.
enum OnboardingStep: String {
    case welcome
    case googleAccount
    case timeZone
    case microphone
    case inputMonitoring
    case shortcut
    case firstConversation
    case completion
    case completed
}
