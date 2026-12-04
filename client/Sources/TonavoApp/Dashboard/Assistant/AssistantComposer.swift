import SwiftUI

/// The panel's text field: type a request, or a follow-up to the last one.
struct AssistantComposer: View {
    let shortcut: VoiceShortcut
    var focusToken: UUID?
    var onSubmit: (String) -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "sparkle")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.gold)
                TextField("Ask Tonavo to plan, find or move anything…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Theme.TypeScale.body)
                    .lineLimit(1...4)
                    .focused($focused)
                    .onSubmit(send)
                Image(systemName: "return")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            Text("Or press \(shortcut.title)\(shortcut.requiresDoublePress ? " twice" : "") to talk.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textSecondary)
        }
        .onAppear { focused = true }
        .onChange(of: focusToken) { focused = true }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        onSubmit(text)
    }
}
