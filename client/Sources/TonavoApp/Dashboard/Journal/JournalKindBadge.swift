import SwiftUI

/// The small square icon on a journal row: what kind of thing happened.
/// Failures are red, changes to the calendar gold, plain answers quiet.
struct JournalKindBadge: View {
    let kind: (label: String, symbolName: String)
    let isError: Bool

    private var tint: Color {
        if isError { return .red }
        return kind.label == "Answered" ? Theme.textSecondary : Theme.gold
    }

    var body: some View {
        Image(systemName: kind.symbolName)
            .font(Theme.TypeScale.caption.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: 28, height: 28)
            .background(tint.opacity(0.14), in: .rect(cornerRadius: Theme.Radius.small + 1))
            .accessibilityHidden(true)
    }
}
