import SwiftUI

/// Names a block of time and books it. Enter adds it, Esc cancels.
///
/// The title is this view's own state, handed back through closures rather than
/// bound to the draft: the draft disappears the instant it is booked, and a
/// binding into something that no longer exists is a crash.
struct BlockNamePopover: View {
    let rangeText: String
    var onTitleChange: (String) -> Void
    var onAdd: (String) -> Void
    var onCancel: () -> Void

    @State private var title: String
    @State private var hasSubmitted = false
    @FocusState private var isFocused: Bool

    init(
        initialTitle: String, rangeText: String, onTitleChange: @escaping (String) -> Void,
        onAdd: @escaping (String) -> Void, onCancel: @escaping () -> Void
    ) {
        self.rangeText = rangeText
        self.onTitleChange = onTitleChange
        self.onAdd = onAdd
        self.onCancel = onCancel
        _title = State(initialValue: initialTitle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Focus time", text: $title)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit(add)
                .onChange(of: title) { onTitleChange(title) }
            Text(rangeText)
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .buttonStyle(.primary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 270)
        .onAppear { isFocused = true }
    }

    /// Pressing Return in the field and the default button both land here;
    /// only the first may book anything.
    private func add() {
        guard !hasSubmitted else { return }
        hasSubmitted = true
        onAdd(title)
    }
}
