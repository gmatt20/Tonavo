import SwiftUI

/// Tonavo's preferences — the "Settings" sidebar destination. Device
/// preferences and account actions share one scroll region, same as every
/// other page in the Dashboard.
struct SettingsView: View {
    @ObservedObject var appState: AppState
    /// Called after an action that invalidates staying on this page —
    /// signing out, deleting the account, or replaying Welcome — so the
    /// Dashboard can switch back to Calendar instead of leaving Settings
    /// selected under content that no longer makes sense to show.
    var onDismiss: () -> Void
    var accountActions: AccountSettingsActions

    @State private var isAccountActionRunning = false
    @State private var inputDevices: [AudioInputDevice] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                header
                microphoneSection
                timeZoneSection
                speakRepliesSection
                ShortcutPreferencesView(appState: appState)
                Rectangle().fill(Theme.border).frame(height: 1)
                AccountSettingsSection(
                    isSignedIn: appState.isSignedIn, actions: accountActions,
                    onDismiss: onDismiss, isRunning: $isAccountActionRunning
                )
            }
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .onAppear { inputDevices = AudioDeviceLister.inputDevices() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("SETTINGS")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.8)
            Text("Make Tonavo yours.")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
        }
    }

    // MARK: - Microphone

    private var microphoneSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Microphone", systemImage: "mic")

            VStack(spacing: 2) {
                microphoneRow(
                    name: "Automatic (built-in preferred)",
                    detail: "Never uses a Bluetooth mic — keeps AirPods audio at full quality.",
                    isSelected: appState.selectedMicrophoneUID == nil
                ) {
                    appState.selectedMicrophoneUID = nil
                }
                ForEach(inputDevices) { device in
                    microphoneRow(
                        name: device.name,
                        detail: device.isBuiltIn ? "Built-in" : nil,
                        isSelected: appState.selectedMicrophoneUID == device.uid
                    ) {
                        appState.selectedMicrophoneUID = device.uid
                    }
                }
            }
            .padding(Theme.Spacing.cardPadding)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border, lineWidth: 1))
        }
    }

    private func microphoneRow(name: String, detail: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(Theme.TypeScale.body)
                        .foregroundStyle(Theme.textPrimary)
                    if let detail {
                        Text(detail)
                            .font(Theme.TypeScale.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.gold)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Timezone

    private var timeZoneSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Timezone", systemImage: "globe")

            TimeZonePreferencesView(appState: appState)
                .padding(Theme.Spacing.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border, lineWidth: 1))
        }
    }

    // MARK: - Speak replies

    private var speakRepliesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Voice", systemImage: "speaker.wave.2")

            Toggle(isOn: $appState.speakRepliesEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Speak responses aloud")
                        .font(Theme.TypeScale.body)
                        .foregroundStyle(Theme.textPrimary)
                    Text("Hear Tonavo's replies, not just read them.")
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .toggleStyle(.switch)
            .padding(Theme.Spacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border, lineWidth: 1))
        }
    }

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 12))
                .foregroundStyle(Theme.gold)
            Text(title)
                .font(Theme.TypeScale.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.5)
        }
    }
}

#Preview {
    SettingsView(appState: AppState(), onDismiss: {}, accountActions: .preview)
}
