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
        VStack(alignment: .leading, spacing: 12) {
            Label("Account", systemImage: "person.crop.circle")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)

            Text(isSignedIn ? "Connected with Google" : "Signed out")
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.textPrimary)

            HStack {
                Button("View Welcome", action: showWelcome)
                    .buttonStyle(.bordered)
                Spacer()
                if isSignedIn {
                    Button("Sign Out", action: signOut)
                        .buttonStyle(.bordered)
                    Button("Delete Account…", role: .destructive, action: confirmDeletion)
                        .buttonStyle(.bordered)
                }
            }
            .disabled(isRunning)

            if isRunning {
                ProgressView(status)
                    .controlSize(.small)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(.red)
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
        .frame(width: 480)
        .background(Theme.background)
}
