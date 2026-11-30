import SwiftUI

/// A small label above a group of content ("Up next", "Attendees"). Sentence
/// case and muted — it names a group without competing with it.
struct SectionLabel: View {
    private let text: Text

    init(_ key: LocalizedStringKey) {
        text = Text(key)
    }

    /// For text that is data — a date, a name — and must not be looked up as a localized key.
    init(verbatim string: String) {
        text = Text(verbatim: string)
    }

    var body: some View {
        text
            .font(Theme.TypeScale.label)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        SectionLabel("Up next")
        Text("Design review").font(Theme.TypeScale.title)
    }
    .padding(24)
    .surface()
    .padding(40)
    .background(Theme.background)
}
