import SwiftUI

/// Onboarding and the dashboard are destinations inside one application
/// window. The voice overlay has its own independent window and lifecycle.
struct MainAppView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var onboarding: OnboardingProgress
    @ObservedObject var connection: CalendarConnectionModel
    @ObservedObject var permissions: PermissionsModel
    @ObservedObject var firstConversation: FirstConversationModel
    var overlay: OverlayModel
    var onEndOnboardingConversation: () -> Void
    var onSignIn: () -> Void
    var accountActions: AccountSettingsActions
    var onUndoToggle: (UUID) -> Void
    var onDeleteHistoryEntry: (UUID) -> Void
    var onClearHistory: () -> Void
    var onCalendarModeChange: (CalendarViewMode) -> Void
    var onCalendarNavigate: (Int) -> Void
    var onCalendarToday: () -> Void
    var onCalendarSelectDate: (Date) -> Void
    var onCalendarOpenDay: (Date) -> Void
    var onAskRequested: () -> Void
    var onCreateBlock: @MainActor @Sendable (String, DateInterval) -> Void

    var body: some View {
        Group {
            switch onboarding.presentedStep {
            case .welcome:
                OnboardingWelcomeView(shortcut: appState.voiceShortcut, onContinue: onboarding.finishWelcome)
                    .safeAreaPadding(.top, 24)
            case .googleAccount:
                OnboardingAccountView(connection: connection, missingPermissions: appState.googlePermissions?.missing ?? [], onBack: onboarding.showWelcome, onContinue: continueAccount)
                    .safeAreaPadding(.top, 24)
            case .timeZone:
                OnboardingTimeZoneView(appState: appState, onBack: onboarding.showAccount, onContinue: onboarding.finishTimeZone)
                    .safeAreaPadding(.top, 24)
            case .microphone:
                OnboardingMicrophoneView(permissions: permissions, onBack: onboarding.showTimeZone, onContinue: onboarding.finishMicrophone)
                    .safeAreaPadding(.top, 24)
            case .inputMonitoring:
                OnboardingHotkeyAccessView(permissions: permissions, onBack: onboarding.showMicrophone, onContinue: onboarding.finishHotkeyAccess, onChooseCombination: onboarding.showShortcut)
                    .safeAreaPadding(.top, 24)
            case .shortcut:
                OnboardingShortcutView(appState: appState, onBack: onboarding.showHotkeyAccess, onContinue: continueShortcut)
                    .safeAreaPadding(.top, 24)
            case .firstConversation:
                OnboardingFirstConversationView(
                    appState: appState, conversation: firstConversation, overlay: overlay,
                    onBack: onboarding.showShortcut, onContinue: onboarding.finishFirstConversation
                )
                .safeAreaPadding(.top, 24)
                .onDisappear(perform: onEndOnboardingConversation)
            case .completion:
                OnboardingCompletionView(shortcut: appState.voiceShortcut, onFinish: onboarding.finishSetup)
                    .safeAreaPadding(.top, 24)
            default:
                DashboardView(
                    appState: appState, onSignIn: onSignIn, accountActions: accountActions,
                    onUndoToggle: onUndoToggle, onDeleteHistoryEntry: onDeleteHistoryEntry, onClearHistory: onClearHistory,
                    onCalendarModeChange: onCalendarModeChange, onCalendarNavigate: onCalendarNavigate,
                    onCalendarToday: onCalendarToday, onCalendarSelectDate: onCalendarSelectDate, onCalendarOpenDay: onCalendarOpenDay, onAskRequested: onAskRequested
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .environment(\.blockCreator, BlockCreator(create: onCreateBlock))
    }

    private func continueShortcut() {
        permissions.refresh()
        guard !appState.voiceShortcut.requiresDoublePress || permissions.hotkeyGranted else {
            onboarding.showHotkeyAccess()
            return
        }
        onboarding.finishShortcut()
    }

    private func continueAccount() {
        guard connection.state == .connected else { return }
        onboarding.finishAccount()
    }
}
