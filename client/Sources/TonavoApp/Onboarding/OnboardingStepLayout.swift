import SwiftUI

/// Shared composition for setup: one heading, one task, one primary action.
struct OnboardingStepLayout<Content: View>: View {
    /// Setup is seven numbered steps; the welcome and completion screens frame them.
    static var totalSteps: Int { 7 }

    let number: Int
    let title: String
    let detail: String
    let onBack: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                HStack {
                    Button("Back", systemImage: "chevron.left", action: onBack)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    OnboardingProgressDots(current: number, total: Self.totalSteps)
                }
                .font(Theme.TypeScale.body)

                TonavoMark(tint: Theme.gold)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 10) {
                    Text(title)
                        .font(Theme.TypeScale.display)
                        .accessibilityAddTraits(.isHeader)
                    Text(detail)
                        .font(Theme.TypeScale.subtitle)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 16) {
                    content
                }
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(Theme.Spacing.margin)
            .padding(.vertical, 32)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.textPrimary)
        .background(Theme.background)
    }
}
