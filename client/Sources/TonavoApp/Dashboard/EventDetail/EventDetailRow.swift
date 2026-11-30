import SwiftUI

/// An icon and a line of detail — location, calendar — on an event.
struct EventDetailRow<Content: View>: View {
    let symbolName: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbolName)
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            content
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.textPrimary)
        }
    }
}
