import Foundation

/// Services stay in AppDelegate; Settings and its previews only receive actions.
@MainActor
struct AccountSettingsActions {
    var signOut: () async -> Void
    var deleteAccount: () async throws -> Void
    var showWelcome: () -> Void

    static let preview = AccountSettingsActions(signOut: {}, deleteAccount: {}, showWelcome: {})
}
