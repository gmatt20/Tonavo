import SwiftUI

/// Which inline destination the main content area shows.
enum DashboardSection: CaseIterable {
    case home, journal, settings

    var label: String {
        switch self {
        case .home: "Home"
        case .journal: "Journal"
        case .settings: "Settings"
        }
    }

    var symbolName: String {
        switch self {
        case .home: "house"
        case .journal: "book.closed"
        case .settings: "gearshape"
        }
    }
}

/// The left navigation column — workspace sections, connection status, and
/// the active shortcut, replacing the old single-column hero. Purely
/// chrome: which section is active lives in `DashboardView`.
struct Sidebar: View {
    @Binding var selection: DashboardSection
    var voiceShortcut: VoiceShortcut

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandRow
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 28)

            Text("WORKSPACE")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.8)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)

            VStack(spacing: 2) {
                ForEach(DashboardSection.allCases, id: \.self) { section in
                    SidebarRow(
                        label: section.label, symbolName: section.symbolName,
                        isSelected: section == selection
                    ) {
                        selection = section
                    }
                }
            }
            .padding(.horizontal, 12)

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 10) {
                Rectangle().fill(Theme.border).frame(height: 1)
                HStack(spacing: 6) {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                    Text("Google Calendar synced")
                        .font(.system(size: 11, design: .rounded))
                }
                HStack(spacing: 6) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 10))
                    Text(voiceShortcut.startInstruction)
                        .font(.system(size: 11, design: .rounded))
                }
                HStack(spacing: 6) {
                    Image(systemName: "command")
                        .font(.system(size: 10))
                    Text("K to ask")
                        .font(.system(size: 11, design: .rounded))
                }
            }
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .frame(width: 260)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.border).frame(width: 1)
        }
    }

    private var brandRow: some View {
        HStack(spacing: 12) {
            TonavoMark(tint: Theme.gold)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            Text("Tonavo")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
        }
    }
}

private struct SidebarRow: View {
    let label: String
    let symbolName: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbolName)
                    .font(.system(size: 13))
                    .frame(width: 18)
                Text(label)
                    .font(
                        .system(
                            size: 13, weight: isSelected ? .semibold : .regular, design: .rounded))
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                isSelected ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    Sidebar(selection: .constant(.home), voiceShortcut: .rightOption)
        .frame(height: 600)
        .background(Theme.background)
}
