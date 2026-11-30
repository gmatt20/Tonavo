import SwiftUI

/// A quiet notice that Google access is incomplete, with the way to fix it.
/// Names what Tonavo can't do rather than saying only that something failed.
struct PermissionBanner: View {
    let summary: String
    var onReconnect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.gold)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textPrimary)
                Text("Reconnect Google and keep every permission ticked.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 12)
            Button("Reconnect", action: onReconnect)
                .buttonStyle(.bordered)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .surface(radius: Theme.Radius.medium)
        .padding(.horizontal, Theme.Spacing.margin)
        .padding(.bottom, 12)
    }
}

#Preview {
    PermissionBanner(
        summary: GooglePermissionsStatus(connected: true, missing: [.calendarEvents]).summary ?? "", onReconnect: {}
    )
    .frame(width: 760)
    .background(Theme.background)
}
