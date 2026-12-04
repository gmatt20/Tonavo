import SwiftUI

/// Tonavo's preferences — the "Settings" sidebar destination: a few groups of
/// rows, each name on the left and its control on the right.
struct SettingsView: View {
    @ObservedObject var appState: AppState
    /// Called after an action that invalidates staying on this page —
    /// signing out, deleting the account, or replaying Welcome — so the
    /// Dashboard can switch back to Calendar instead of leaving Settings
    /// selected under content that no longer makes sense to show.
    var onDismiss: () -> Void
    var accountActions: AccountSettingsActions
    /// Runs Google sign-in again — the way to grant a permission left off the first time.
    var onReconnectGoogle: () -> Void

    @State private var isAccountActionRunning = false
    @State private var inputDevices: [AudioInputDevice] = []
    @Environment(\.timeZone) private var systemTimeZone

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Settings")
                    .font(Theme.TypeScale.display)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                voiceGroup
                calendarGroup
                MemorySettingsSection(appState: appState)
                GooglePermissionsSection(status: appState.googlePermissions, onReconnect: onReconnectGoogle)
                AccountSettingsSection(
                    isSignedIn: appState.isSignedIn, actions: accountActions,
                    onDismiss: onDismiss, isRunning: $isAccountActionRunning
                )
            }
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
            // Clears the traffic lights, which float over the top of this column.
            .padding(.top, 44)
            .padding(.horizontal, Theme.Spacing.margin)
            .padding(.bottom, Theme.Spacing.margin)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .onAppear { inputDevices = AudioDeviceLister.inputDevices() }
    }

    private var voiceGroup: some View {
        SettingsGroup(title: "Voice") {
            ShortcutPreferencesView(appState: appState)
            if FeatureFlags.spokenReplies {
                SettingsRow(title: "Speak responses aloud", detail: "Hear Tonavo’s replies, not just read them.") {
                    Toggle("Speak responses aloud", isOn: $appState.speakRepliesEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Theme.gold)
                }
            }
            SettingsRow(
                title: "Microphone",
                detail: "Automatic never uses a Bluetooth mic, which keeps AirPods audio at full quality."
            ) {
                Picker("Microphone", selection: $appState.selectedMicrophoneUID) {
                    Text("Automatic").tag(String?.none)
                    Divider()
                    ForEach(inputDevices) { device in Text(device.name).tag(String?.some(device.uid)) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
        }
    }

    private var calendarGroup: some View {
        SettingsGroup(title: "Calendar") {
            SettingsRow(
                title: "Time zone",
                detail: TimeZonePicker.summary(override: appState.timeZoneOverride, system: systemTimeZone)
            ) {
                TimeZonePicker(appState: appState)
            }
        }
    }
}

#Preview {
    SettingsView(appState: AppState(), onDismiss: {}, accountActions: .preview, onReconnectGoogle: {})
}
