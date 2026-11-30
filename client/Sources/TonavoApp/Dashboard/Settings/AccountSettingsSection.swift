import SwiftUI

struct AccountSettingsSection: View {
    var isSignedIn: Bool
    var actions: AccountSettingsActions
    var onDismiss: () -> Void
    @Binding var isRunning: Bool
    @State private var isConfirmingDeletion = false
    @State private var errorMessage: String?
    @State private var status = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsGroup(title: "Account") {
                SettingsRow(title: "Google account", detail: isSignedIn ? "Connected" : "Signed out") {
                    if isSignedIn {
                        Button("Sign Out", action: signOut)
                            .buttonStyle(.bordered)
                    }
                }
                SettingsRow(title: "Welcome tour", detail: "Replay the introduction.") {
                    Button("View", action: showWelcome)
                        .buttonStyle(.bordered)
                }
                if isSignedIn {
                    SettingsRow(
                        title: "Delete account",
                        detail: "Permanently deletes your Tonavo account and history. Your Google calendar is untouched."
                    ) {
                        Button("Delete…", role: .destructive, action: confirmDeletion)
                            .buttonStyle(.bordered)
                    }
                }
            }
            .disabled(isRunning)

            if isRunning {
                ProgressView(status)
                    .controlSize(.small)
                    .padding(.horizontal, 4)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .confirmationDialog("Delete your Tonavo account?", isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
            Button("Delete Account", role: .destructive, action: deleteAccount)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes your Tonavo account, conversation history, and stored calendar connection. Your Google account and calendar events stay in place. This cannot be undone.")
        }
    }

    private func showWelcome() {
        onDismiss()
        actions.showWelcome()
    }

    private func confirmDeletion() {
        errorMessage = nil
        isConfirmingDeletion = true
    }

    private func signOut() {
        guard !isRunning else { return }
        isRunning = true
        errorMessage = nil
        status = "Signing out…"
        Task { @MainActor in
            await actions.signOut()
            isRunning = false
            onDismiss()
        }
    }

    private func deleteAccount() {
        guard !isRunning else { return }
        isRunning = true
        errorMessage = nil
        status = "Deleting your account…"
        Task { @MainActor in
            defer { isRunning = false }
            do {
                try await actions.deleteAccount()
                onDismiss()
            } catch {
                // Service errors may contain provider details. Keep the UI
                // actionable without displaying tokens or raw responses.
                errorMessage = "Couldn’t delete your account. Check your connection and try again."
            }
        }
    }
}

#Preview {
    AccountSettingsSection(isSignedIn: true, actions: .preview, onDismiss: {}, isRunning: .constant(false))
        .padding(32)
        .frame(width: 560)
        .background(Theme.background)
}
