import SwiftUI

struct OnboardingHotkeyAccessView: View {
    @ObservedObject var permissions: PermissionsModel
    var onBack: () -> Void
    var onContinue: () -> Void

    var body: some View {
        OnboardingStepLayout(
            number: 5, title: "Ready from any app.",
            detail: "Give your shortcut permission to reach Tonavo while you’re working somewhere else.", onBack: onBack
        ) {
            Text("Tonavo observes modifier-key changes to recognize your shortcut outside the app, without recording what you type. Existing global-input access is recognized; otherwise, macOS Accessibility access enables the shortcut.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)
            Text("You don’t need to enable Input Monitoring separately for this shortcut.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)

            if permissions.hotkeyGranted {
                Label("Shortcut access is on.", systemImage: "checkmark.circle.fill")
                Button("Continue", action: continueSetup)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.jade)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            } else {
                Text("Allow Tonavo in System Settings → Privacy & Security → Accessibility. We’ll check again when you return. If macOS asks you to reopen Tonavo, your setup progress will be saved.")
                    .font(Theme.TypeScale.body)
                Button("Allow shortcut access", action: permissions.requestHotkey)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.jade)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                Button("Open Accessibility Settings", action: permissions.openHotkeySettings)
                    .buttonStyle(.glass)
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
