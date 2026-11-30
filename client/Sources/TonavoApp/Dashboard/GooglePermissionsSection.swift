import SwiftUI

/// Settings: every Google permission Tonavo uses, whether it is granted, and
/// why it is needed — so nothing about access is a surprise.
struct GooglePermissionsSection: View {
    let status: GooglePermissionsStatus?
    var onReconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Google permissions")
                .font(Theme.TypeScale.title)
            Text("Tonavo asks for calendar access only — never your email, contacts or files.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.textSecondary)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(GooglePermission.allCases) { permission in
                    HStack(alignment: .top, spacing: 10) {
                        icon(for: permission)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(permission.title).font(Theme.TypeScale.body.weight(.medium))
                            Text(permission.purpose)
                                .font(Theme.TypeScale.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(statusWord(for: permission))
                }
            }
            .padding(Theme.Spacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
            HStack(spacing: 12) {
                Button("Reconnect Google", action: onReconnect)
                Link("Manage in your Google Account", destination: URL(string: "https://myaccount.google.com/permissions")!)
                    .font(Theme.TypeScale.body)
            }
        }
    }

    private func isGranted(_ permission: GooglePermission) -> Bool? {
        guard let status else { return nil }
        return status.connected && !status.missing.contains(permission)
    }

    @ViewBuilder
    private func icon(for permission: GooglePermission) -> some View {
        switch isGranted(permission) {
        case true: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.gold)
        case false: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        default: Image(systemName: "circle.dotted").foregroundStyle(Theme.textSecondary)
        }
    }

    private func statusWord(for permission: GooglePermission) -> String {
        switch isGranted(permission) {
        case true: "Granted"
        case false: "Turned off"
        default: "Checking"
        }
    }
}

#Preview {
    GooglePermissionsSection(status: GooglePermissionsStatus(connected: true, missing: [.calendarList]), onReconnect: {})
        .padding(32)
        .frame(width: 640)
        .background(Theme.background)
}
