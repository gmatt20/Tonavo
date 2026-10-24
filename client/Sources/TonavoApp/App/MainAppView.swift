import SwiftUI

/// Onboarding and the dashboard are destinations inside one application
/// window. The voice overlay has its own independent window and lifecycle.
struct MainAppView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var onboarding: OnboardingProgress
    @ObservedObject var connection: CalendarConnectionModel
    @ObservedObject var permissions: PermissionsModel
    var onSignIn: () -> Void
    var accountActions: AccountSettingsActions
    var onUndoToggle: (UUID) -> Void
    var onDeleteHistoryEntry: (UUID) -> Void
    var onClearHistory: () -> Void

    var body: some View {
        Group {
            switch onboarding.presentedStep {
            case .welcome:
                OnboardingWelcomeView(onContinue: onboarding.finishWelcome)
                    .safeAreaPadding(.top, 24)
            case .googleAccount:
                OnboardingAccountView(connection: connection, onBack: onboarding.showWelcome, onContinue: continueAccount)
                    .safeAreaPadding(.top, 24)
            case .timeZone:
                OnboardingTimeZoneView(appState: appState, onBack: onboarding.showAccount, onContinue: onboarding.finishTimeZone)
                    .safeAreaPadding(.top, 24)
            case .microphone:
                OnboardingMicrophoneView(permissions: permissions, onBack: onboarding.showTimeZone, onContinue: onboarding.finishMicrophone)
                    .safeAreaPadding(.top, 24)
            case .inputMonitoring:
                OnboardingHotkeyAccessView(permissions: permissions, onBack: onboarding.showMicrophone, onContinue: onboarding.finishHotkeyAccess)
                    .safeAreaPadding(.top, 24)
            default:
                DashboardView(
                    appState: appState, onSignIn: onSignIn, accountActions: accountActions,
                    onUndoToggle: onUndoToggle, onDeleteHistoryEntry: onDeleteHistoryEntry, onClearHistory: onClearHistory
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
    }

    private func continueAccount() {
        guard connection.state == .connected else { return }
        onboarding.finishAccount()
    }
}
