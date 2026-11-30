import SwiftUI

/// Settings: every Google permission Tonavo uses, whether it is granted, and
/// why it is needed — so nothing about access is a surprise.
struct GooglePermissionsSection: View {
    let status: GooglePermissionsStatus?
    var onReconnect: () -> Void

    var body: some View {
        SettingsGroup(
            title: "Google permissions",
            footer: "Tonavo asks for calendar access only — never your email, contacts or files."
        ) {
            ForEach(GooglePermission.allCases) { permission in
                SettingsRow(title: permission.title, detail: permission.purpose) {
                    statusLabel(for: permission)
                }
                .accessibilityElement(children: .combine)
            }
            SettingsRow(title: "Connection") {
                HStack(spacing: 12) {
                    Link("Manage in Google", destination: URL(string: "https://myaccount.google.com/permissions")!)
                        .font(Theme.TypeScale.body)
                    Button("Reconnect", action: onReconnect)
                        .buttonStyle(.bordered)
                }
            }
        }
    }

    private func isGranted(_ permission: GooglePermission) -> Bool? {
        guard let status else { return nil }
        return status.connected && !status.missing.contains(permission)
    }

    @ViewBuilder
    private func statusLabel(for permission: GooglePermission) -> some View {
        switch isGranted(permission) {
        case true:
            Label("Granted", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Theme.gold)
        case false:
            Label("Turned off", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        default:
            Label("Checking…", systemImage: "circle.dotted")
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

#Preview {
    GooglePermissionsSection(status: GooglePermissionsStatus(connected: true, missing: [.calendarList]), onReconnect: {})
        .padding(32)
        .frame(width: 640)
        .background(Theme.background)
}
