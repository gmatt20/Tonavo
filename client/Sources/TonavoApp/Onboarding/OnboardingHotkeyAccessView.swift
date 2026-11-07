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
                .foregroundStyle(.secondary)

            if permissions.hotkeyGranted {
                Label("Shortcut access is on.", systemImage: "checkmark.circle.fill")
                Button("Continue", action: continueSetup)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            } else {
                Text("Turn on Tonavo in System Settings → Privacy & Security → Input Monitoring. We’ll check again when you return. If macOS asks you to quit and reopen Tonavo, your setup progress will be saved.")
                    .font(Theme.TypeScale.body)
                Button("Allow shortcut access", action: permissions.requestHotkey)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                Button("Open Input Monitoring Settings", action: permissions.openHotkeySettings)
                    .buttonStyle(.glass)
                Text("If Tonavo isn’t listed, click + in Input Monitoring and add the app shown in Finder.")
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(.secondary)
                Button("Show Tonavo in Finder", action: permissions.revealApplication)
                    .buttonStyle(.glass)
                if let onChooseCombination {
                    Button("Use a key combination instead", action: onChooseCombination)
                        .buttonStyle(.plain)
                    Text("A registered key combination works without Input Monitoring.")
                        .font(Theme.TypeScale.body)
                        .foregroundStyle(.secondary)
                }
            }
            if let error = permissions.settingsError {
                Text(error).font(Theme.TypeScale.body).foregroundStyle(.secondary)
            }
            Button("Check access again", action: permissions.refresh)
                .buttonStyle(.plain)
        }
        .onAppear(perform: permissions.refresh)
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
