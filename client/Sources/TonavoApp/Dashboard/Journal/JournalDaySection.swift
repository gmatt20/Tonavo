import SwiftUI

/// One day of the feed: its heading, then its rows in a single panel
/// separated by hairlines — a list, not a stack of cards.
struct JournalDaySection<Item: Identifiable, Row: View>: View {
    let day: JournalDay<Item>
    @ViewBuilder var row: (Item) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(verbatim: journalDayLabel(day.date))
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(day.items.enumerated()), id: \.element.id) { index, item in
                    row(item)
                    if index < day.items.count - 1 {
                        Rectangle()
                            .fill(Theme.border.opacity(0.5))
                            .frame(height: 0.5)
                            .padding(.leading, 52)
                    }
                }
            }
            .surface(radius: Theme.Radius.medium)
        }
    }
}
