import SwiftUI

/// One destination in the sidebar: an icon and a label, softly filled when
/// it is the one on screen.
struct SidebarRow: View {
    let label: String
    let symbolName: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(label, systemImage: symbolName)
                .font(Theme.TypeScale.body.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(isSelected ? Theme.selected : .clear, in: .rect(cornerRadius: Theme.Radius.medium))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
