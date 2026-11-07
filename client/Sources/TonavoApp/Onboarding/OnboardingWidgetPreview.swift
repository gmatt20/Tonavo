import SwiftUI

/// The real widget at rest, presented as an illustration. No microphone,
/// calendar request, or permission prompt is started by this view.
struct OnboardingWidgetPreview: View {
    var shortcut: VoiceShortcut = .rightOption
    @StateObject private var model = OverlayModel()

    var body: some View {
        VStack(spacing: 16) {
            OverlayView(model: model, onDismiss: {}, onConfirm: {})
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Text("A small presence. Wherever your day takes you.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .onAppear { model.shortcut = shortcut }
        .onChange(of: shortcut) { _, shortcut in model.shortcut = shortcut }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Voice widget preview. \(shortcut.startInstruction) after setup.")
    }
}

#Preview {
    OnboardingWidgetPreview()
        .padding(40)
        .background(Theme.background)
}
