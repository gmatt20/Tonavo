import SwiftUI

struct OnboardingFirstConversationView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var conversation: FirstConversationModel
    @ObservedObject var overlay: OverlayModel
    var onBack: () -> Void
    var onContinue: () -> Void

    var body: some View {
        OnboardingStepLayout(
            number: 7, title: "Say hello to your day.",
            detail: "Let’s check your calendar together. \(appState.voiceShortcut.startInstruction).", onBack: onBack
        ) {
            Text("“What’s on my calendar tomorrow?”")
                .font(Theme.TypeScale.subtitle)
                .textSelection(.enabled)
            Text("Press \(appState.voiceShortcut.title) once when you’re done speaking. You can try this while another app is active, too.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)

            switch overlay.state {
            case .connecting: ProgressView("Connecting…")
            case .listening: Label("Listening in the voice widget…", systemImage: "mic")
            case .working: ProgressView(overlay.workingStatus)
            default: EmptyView()
            }

            if !conversation.transcript.isEmpty {
                Text("You said: \(conversation.transcript)")
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(.secondary)
            }
            if !conversation.reply.isEmpty {
                Text(conversation.reply)
                    .font(Theme.TypeScale.subtitle)
                    .textSelection(.enabled)
            }
            if let error = conversation.errorMessage {
                Text(error)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(.secondary)
                Text("Press the shortcut once to speak again, or close the widget and double-press to restart.")
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(.secondary)
            }
            if conversation.canComplete {
                Label("Your first conversation is complete.", systemImage: "checkmark.circle.fill")
            }
            Button("Continue", action: finishConversation)
                .buttonStyle(.glassProminent)
                .tint(Theme.brand)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(!conversation.canComplete)
            if !conversation.canComplete {
                Button("Skip for now", action: onContinue)
                    .buttonStyle(.plain)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func finishConversation() {
        guard conversation.canComplete else { return }
        onContinue()
    }
}

#Preview {
    OnboardingFirstConversationView(
        appState: AppState(), conversation: FirstConversationModel(), overlay: OverlayModel(), onBack: {}, onContinue: {}
    )
    .frame(width: 760, height: 700)
}
