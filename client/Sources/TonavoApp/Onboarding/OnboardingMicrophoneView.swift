import SwiftUI

struct OnboardingMicrophoneView: View {
    @ObservedObject var permissions: PermissionsModel
    var onBack: () -> Void
    var onContinue: () -> Void

    var body: some View {
        OnboardingStepLayout(
            number: 4, title: "Let your day hear you.",
            detail: "Allow microphone access so you can speak naturally to Tonavo.", onBack: onBack
        ) {
            Text("Tonavo captures audio when you activate the voice widget. Audio goes to our server and Deepgram for transcription; the transcript and calendar context are used to understand your request.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)
            Text("The built-in microphone is preferred, keeping AirPods free for playback. You can choose another microphone in Settings.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)

            switch permissions.microphone {
            case .authorized:
                Label("Microphone access is on.", systemImage: "checkmark.circle.fill")
                Button("Continue", action: continueSetup)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            case .notDetermined:
                Button("Allow microphone", action: requestMicrophone)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
                    .disabled(permissions.isRequestingMicrophone)
                    .keyboardShortcut(.defaultAction)
                if permissions.isRequestingMicrophone { ProgressView("Waiting for your choice…") }
            case .denied:
                Text("In Privacy & Security → Microphone, turn on Tonavo. We’ll check again when you return.")
                    .font(Theme.TypeScale.body)
                Button("Open System Settings", action: permissions.openMicrophoneSettings)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
            case .restricted:
                Text("Microphone access is restricted on this Mac. Your device administrator may need to allow it before Tonavo can listen.")
                    .font(Theme.TypeScale.body)
            }
            if let error = permissions.settingsError {
                Text(error).font(Theme.TypeScale.body).foregroundStyle(.secondary)
            }
            Button("Check access again", action: permissions.refresh)
                .buttonStyle(.plain)
                .disabled(permissions.isRequestingMicrophone)
        }
        .onAppear(perform: permissions.refresh)
    }

    private func requestMicrophone() {
        Task { await permissions.requestMicrophone() }
    }

    private func continueSetup() {
        permissions.refresh()
        guard permissions.microphone == .authorized else { return }
        onContinue()
    }
}

#Preview("Denied") {
    OnboardingMicrophoneView(permissions: PermissionsModel(services: .preview(microphone: .denied)), onBack: {}, onContinue: {})
        .frame(width: 760, height: 700)
}

#Preview("Ready") {
    OnboardingMicrophoneView(permissions: PermissionsModel(services: .preview()), onBack: {}, onContinue: {})
        .frame(width: 760, height: 700)
}
