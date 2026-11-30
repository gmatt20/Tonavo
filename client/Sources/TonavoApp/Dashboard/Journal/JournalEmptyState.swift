import SwiftUI

/// Shown before anything has been asked, and when a search finds nothing.
struct JournalEmptyState: View {
    let title: String
    let detail: String
    var symbolName = "waveform"

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbolName)
                .font(.title2)
                .foregroundStyle(Theme.gold)
                .frame(width: 48, height: 48)
                .background(Theme.gold.opacity(0.12), in: .circle)
                .accessibilityHidden(true)
            Text(title)
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.textPrimary)
            Text(detail)
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }
}
