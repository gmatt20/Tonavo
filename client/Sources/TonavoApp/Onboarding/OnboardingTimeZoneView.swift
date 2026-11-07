import SwiftUI

struct OnboardingTimeZoneView: View {
    @ObservedObject var appState: AppState
    var onBack: () -> Void
    var onContinue: () -> Void

    var body: some View {
        OnboardingStepLayout(
            number: 3, title: "The right time. Your time.",
            detail: "When you say “tomorrow” or “after lunch,” Tonavo uses your time zone to put it in the right place.",
            onBack: onBack
        ) {
            TimeZonePreferencesView(appState: appState)
            Text("Automatic updates with your Mac. Choose another time zone if you plan your day somewhere else.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)
            Button("Continue", action: onContinue)
                .buttonStyle(.glassProminent)
                .tint(Theme.brand)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
    }
}

#Preview {
    OnboardingTimeZoneView(appState: AppState(), onBack: {}, onContinue: {})
        .frame(width: 760, height: 700)
}
