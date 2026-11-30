import SwiftUI

/// A ⌘K quick-command sheet: type a request or pick a suggestion, and it runs
/// through the exact same pipeline as voice/text. The fast path for people who
/// don't want to press the hotkey first — and the clearest signal that the app
/// is something you *ask*, not just something you look at.
struct CommandPalette: View {
    var onSubmit: (String) -> Void
    var onDismiss: () -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private static let suggestions: [(String, String)] = [
        ("Plan my week", "Plan my week: "),
        ("What's my day?", "What's my day?"),
        ("Find focus time", "Find me some focus time"),
        ("What's on tomorrow?", "What's on my calendar tomorrow?"),
        ("Move something", "Move my next meeting later."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "sparkle")
                    .foregroundStyle(Theme.gold)
                TextField("Ask Tonavo to plan, find, or move anything…", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($isFocused)
                    .onSubmit(submit)
                Button("Cancel", action: onDismiss)
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(16)
            .surface(radius: Theme.Radius.medium)

            VStack(alignment: .leading, spacing: 4) {
                Text("Suggestions")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                ForEach(Array(Self.suggestions.enumerated()), id: \.offset) { _, item in
                    Button {
                        // Pre-fill rather than submit: these are starting
                        // points the user completes, not canned commands.
                        text = item.1
                        isFocused = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.up.left")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.gold)
                            Text(item.0)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(Theme.background)
        .onAppear { isFocused = true }
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onSubmit(trimmed)
        onDismiss()
    }
}
