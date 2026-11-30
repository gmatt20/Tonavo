import SwiftUI

struct OnboardingHotkeyAccessView: View {
    @ObservedObject var permissions: PermissionsModel
    var onBack: () -> Void
    var onContinue: () -> Void
    var onChooseCombination: (() -> Void)? = nil

    var body: some View {
        OnboardingStepLayout(
            number: 5, title: "Ready from any app.",
            detail: "Allow Input Monitoring so your shortcut can reach Tonavo while you’re working somewhere else.", onBack: onBack
        ) {
            Text("Tonavo listens for modifier-key changes to recognize your shortcut. It doesn’t read ordinary keystrokes or record what you type.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.textSecondary)

            if permissions.hotkeyGranted {
                OnboardingStatusRow(kind: .success, text: "Shortcut access is on.")
                Button("Continue", action: continueSetup)
                    .buttonStyle(.primary)
                    .keyboardShortcut(.defaultAction)
            } else {
                OnboardingStatusRow(kind: .attention, text: "Shortcut access is off.")
                Text("Turn on Tonavo in System Settings → Privacy & Security → Input Monitoring. We’ll check again when you return. If macOS asks you to quit and reopen Tonavo, your setup progress will be saved.")
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 12) {
                    Button("Allow shortcut access", action: permissions.requestHotkey)
                        .buttonStyle(.primary)
                        .keyboardShortcut(.defaultAction)
                    Button("Open Input Monitoring Settings", action: permissions.openHotkeySettings)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
                troubleshooting
            }
            if let error = permissions.settingsError {
                Text(error).font(Theme.TypeScale.body).foregroundStyle(Theme.textSecondary)
            }
            Button("Check access again", action: permissions.refresh)
                .buttonStyle(.plain)
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.textSecondary)
        }
        .onAppear(perform: permissions.refresh)
    }

    /// Kept out of the way until needed: most people never see these.
    private var troubleshooting: some View {
        DisclosureGroup("Having trouble?") {
            VStack(alignment: .leading, spacing: 12) {
                Text("If Tonavo isn’t listed, click + in Input Monitoring and add the app shown in Finder.")
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textSecondary)
                Button("Show Tonavo in Finder", action: permissions.revealApplication)
                    .buttonStyle(.bordered)
                if let onChooseCombination {
                    Text("A registered key combination works without Input Monitoring.")
                        .font(Theme.TypeScale.body)
                        .foregroundStyle(Theme.textSecondary)
                    Button("Use a key combination instead", action: onChooseCombination)
                        .buttonStyle(.bordered)
                }
            }
            .padding(.top, 8)
        }
        .font(Theme.TypeScale.body)
        .foregroundStyle(Theme.textSecondary)
    }

    private func continueSetup() {
        permissions.refresh()
        guard permissions.hotkeyGranted else { return }
        onContinue()
    }
}

#Preview {
    OnboardingHotkeyAccessView(permissions: PermissionsModel(services: .preview(hotkey: false)), onBack: {}, onContinue: {})
        .frame(width: 760, height: 700)
}
