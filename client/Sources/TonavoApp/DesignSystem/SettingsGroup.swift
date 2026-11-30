import SwiftUI

/// A titled group of settings: one panel, its rows separated by hairlines,
/// with an optional note beneath. The shape every settings screen uses, so
/// they read as one family instead of a pile of cards.
struct SettingsGroup<Content: View>: View {
    let title: String
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(verbatim: title)
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                Group(subviews: content) { subviews in
                    ForEach(subviews) { subview in
                        subview
                        if subview.id != subviews.last?.id {
                            Rectangle()
                                .fill(Theme.border.opacity(0.5))
                                .frame(height: 0.5)
                                .padding(.leading, 14)
                        }
                    }
                }
            }
            .surface(radius: Theme.Radius.medium)
            if let footer {
                Text(footer)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
