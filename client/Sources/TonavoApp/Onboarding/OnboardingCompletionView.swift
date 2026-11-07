import SwiftUI

struct OnboardingCompletionView: View {
    var shortcut: VoiceShortcut
    var onFinish: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.section) {
                TonavoMark(tint: Theme.gold)
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text("Your day has a voice.")
                    .font(Theme.TypeScale.display)
                    .accessibilityAddTraits(.isHeader)
                Text("Spend less time managing your calendar.\nMore time living your day.")
                    .font(Theme.TypeScale.subtitle)
                    .foregroundStyle(.secondary)
                Text("\(shortcut.startInstruction) whenever you need a little room in your day.")
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(.secondary)
                Button("Start my day", action: onFinish)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 520)
            .padding(Theme.Spacing.margin)
            .padding(.vertical, 64)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.textPrimary)
        .background(Theme.background)
    }
}

#Preview {
    OnboardingCompletionView(shortcut: .rightOption, onFinish: {})
        .frame(width: 760, height: 700)
}
