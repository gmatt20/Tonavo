import SwiftUI

/// Tonavo's preferences — presented as a sheet from the Dashboard's gear
/// icon. Device preferences and account actions share one scroll region.
struct SettingsView: View {
    @ObservedObject var appState: AppState
    var onDismiss: () -> Void
    var accountActions: AccountSettingsActions

    @State private var isAccountActionRunning = false
    @State private var inputDevices: [AudioInputDevice] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
            HStack {
                Text("Settings")
                    .font(Theme.TypeScale.display)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                Button("Done", action: onDismiss)
                    .buttonStyle(.glassProminent)
                    .disabled(isAccountActionRunning)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                    microphoneSection
                    timeZoneSection
                    speakRepliesSection
                    ShortcutPreferencesView(appState: appState)
                    Divider()
                    AccountSettingsSection(
                        isSignedIn: appState.isSignedIn, actions: accountActions,
                        onDismiss: onDismiss, isRunning: $isAccountActionRunning
                    )
                }
                .padding(.bottom, 4)
            }
        }
        .padding(Theme.Spacing.margin)
        .frame(width: 520, height: 640)
        .interactiveDismissDisabled(isAccountActionRunning)
        .background(Theme.background)
        .onAppear { inputDevices = AudioDeviceLister.inputDevices() }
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
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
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
                            .foregroundStyle(Theme.textPrimary.opacity(0.5))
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
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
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
                        .foregroundStyle(Theme.textPrimary.opacity(0.5))
                }
            }
            .toggleStyle(.switch)
            .padding(Theme.Spacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 12))
                .foregroundStyle(Theme.gold)
            Text(title)
                .font(Theme.TypeScale.caption.weight(.semibold))
                .foregroundStyle(Theme.textPrimary.opacity(0.5))
                .tracking(0.5)
        }
    }
}

#Preview {
    SettingsView(appState: AppState(), onDismiss: {}, accountActions: .preview)
}
