import SwiftUI

/// Shared composition for setup: one heading, one task, one primary action.
struct OnboardingStepLayout<Content: View>: View {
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
                    Spacer()
                    Text("Step \(number) of 7")
                        .foregroundStyle(.secondary)
                }
                .font(Theme.TypeScale.body)

                TonavoMark(tint: Theme.gold)
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 12) {
                    Text(title)
                        .font(Theme.TypeScale.display)
                        .accessibilityAddTraits(.isHeader)
                    Text(detail)
                        .font(Theme.TypeScale.subtitle)
                        .foregroundStyle(.secondary)
                }
                content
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
