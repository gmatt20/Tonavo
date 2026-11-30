import SwiftUI

struct OnboardingAccountView: View {
    @ObservedObject var connection: CalendarConnectionModel
    /// Permissions Google didn't grant, so a failed connection can say which.
    var missingPermissions: [GooglePermission] = []
    var onBack: () -> Void
    var onContinue: () -> Void

    var body: some View {
        OnboardingStepLayout(
            number: 2, title: "Give your day a connection.",
            detail: "Connect Google Calendar so Tonavo can find space, make plans, and move with your day.",
            onBack: onBack
        ) {
            Label("Google Calendar", systemImage: "calendar")
                .font(Theme.TypeScale.title)

            switch connection.state {
            case .idle, .checking:
                ProgressView("Checking your calendar connection…")
            case .connecting:
                ProgressView("Connecting with Google…")
            case .connected:
                Label("Your calendar is connected.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.textPrimary)
            case .signedOut:
                Text("Choose the Google account you use for your calendar.")
                    .foregroundStyle(.secondary)
            case .failed:
                Text(failureMessage)
                    .foregroundStyle(.secondary)
                Button("Check again", action: refresh)
                    .buttonStyle(.glass)
            }

            Text("Tonavo requests access to view and edit calendar events. Audio is sent for transcription only when you activate the voice widget.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)

            if connection.state == .connected {
                Button("Continue", action: onContinue)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Connect with Google", action: signIn)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
                    .disabled(connection.state.isBusy)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .task { await connection.refresh() }
    }

    /// Names the permission that was turned off, when that is the reason.
    private var failureMessage: String {
        guard !missingPermissions.isEmpty else {
            return "We couldn’t verify calendar access. Check your connection or reconnect with Google."
        }
        let needed = missingPermissions.map { "“\($0.title)”" }.formatted(.list(type: .and))
        return "Google didn’t give Tonavo everything it needs. Reconnect and keep \(needed) ticked."
    }

    private func refresh() {
        Task { await connection.refresh() }
    }

    private func signIn() {
        Task { await connection.signIn() }
    }
}

#Preview {
    OnboardingAccountView(
        connection: CalendarConnectionModel(checkAccess: { true }, connect: {}), onBack: {}, onContinue: {}
    )
    .frame(width: 760, height: 700)
}
