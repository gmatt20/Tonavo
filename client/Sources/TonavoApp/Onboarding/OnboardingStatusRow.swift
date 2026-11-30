import SwiftUI

/// The result of a setup check, as one line: a gold tick when something is on,
/// a caution mark when it needs attention.
struct OnboardingStatusRow: View {
    enum Kind { case success, attention }

    let kind: Kind
    let text: String

    var body: some View {
        Label(text, systemImage: kind == .success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .font(Theme.TypeScale.body.weight(.medium))
            .foregroundStyle(kind == .success ? Theme.gold : Color.orange)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((kind == .success ? Theme.gold : Color.orange).opacity(0.1), in: .rect(cornerRadius: Theme.Radius.medium))
    }
}
