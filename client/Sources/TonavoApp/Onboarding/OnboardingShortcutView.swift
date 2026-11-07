import SwiftUI

struct OnboardingShortcutView: View {
    @ObservedObject var appState: AppState
    var onBack: () -> Void
    var onContinue: () -> Void

    var body: some View {
        OnboardingStepLayout(
            number: 6, title: "A small gesture. Your choice.",
            detail: "Click the shortcut field, then press your own key combination. Or keep double-press Right Option. You can change it later in Settings.", onBack: onBack
        ) {
            ShortcutPreferencesView(appState: appState)
            Text(appState.voiceShortcut.requiresDoublePress
                ? "When a reply is showing, press once to speak again or twice to close the widget."
                : "Press your shortcut to speak again. Use the widget’s close button to dismiss it.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)
            Button("Continue", action: onContinue)
                .buttonStyle(.glassProminent)
                .tint(Theme.brand)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(appState.isRecordingShortcut)
        }
    }
}

#Preview {
    OnboardingShortcutView(appState: AppState(), onBack: {}, onContinue: {})
        .frame(width: 760, height: 700)
}
