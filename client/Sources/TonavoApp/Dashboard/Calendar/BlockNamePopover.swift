import SwiftUI

/// Names a block of time and books it. Enter adds it, Esc cancels.
struct BlockNamePopover: View {
    @Binding var title: String
    let rangeText: String
    var onAdd: () -> Void
    var onCancel: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Focus time", text: $title)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit(onAdd)
            Text(rangeText)
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: onAdd)
                    .buttonStyle(.primary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 270)
        .onAppear { isFocused = true }
    }
}
