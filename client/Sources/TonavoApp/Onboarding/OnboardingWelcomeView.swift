import SwiftUI

struct OnboardingWelcomeView: View {
    var shortcut: VoiceShortcut = .rightOption
    var onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.section) {
                VStack(spacing: 16) {
                    TonavoMark(tint: Theme.gold)
                        .frame(width: 96, height: 96)
                        .accessibilityHidden(true)
                    Text("Tonavo")
                        .font(Theme.TypeScale.display)
                        .accessibilityAddTraits(.isHeader)
                }

                VStack(spacing: 16) {
                    Text("The soul of your day,\nspoken out loud.")
                        .font(.system(.largeTitle, design: .serif, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Create, move, and make room in Google Calendar\nthrough a simple conversation.")
                        .font(Theme.TypeScale.subtitle)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center)

                OnboardingWidgetPreview(shortcut: shortcut)
                    .padding(.vertical, 12)

                VStack(spacing: 16) {
                    Button("Get started", action: onContinue)
                        .buttonStyle(.primary)
                        .keyboardShortcut(.defaultAction)
                    Text("Tonavo listens only when you ask, and only ever touches your calendar.")
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, Theme.Spacing.margin)
            .padding(.vertical, 48)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.textPrimary)
        .background(Theme.background)
    }
}

#Preview("Welcome · Light") {
    OnboardingWelcomeView(onContinue: {})
        .frame(width: 760, height: 700)
        .preferredColorScheme(.light)
}

#Preview("Welcome · Dark") {
    OnboardingWelcomeView(onContinue: {})
        .frame(width: 760, height: 700)
        .preferredColorScheme(.dark)
}
