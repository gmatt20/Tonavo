import SwiftUI

/// The blocks of a proposed plan, one per row with its time, so the plan can
/// be read — and trimmed — before anything is booked. Removing a row drops
/// that block from what "Add to my calendar" will book.
struct PlanBlockList: View {
    let blocks: [ProposedBlockDTO]
    let timeZone: TimeZone
    var onRemove: (ProposedBlockDTO) -> Void

    var body: some View {
        let showsDay = PlanSummary.spansSeveralDays(blocks)
        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(blocks) { block in row(block, showsDay: showsDay) }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 170)
            Text("Adjust it by voice, or remove a block.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textPrimary.opacity(0.45))
        }
        .transition(.opacity)
    }

    private func row(_ block: ProposedBlockDTO, showsDay: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(block.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(PlanSummary.blockLabel(block, showsDay: showsDay, timeZone: timeZone))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary.opacity(0.6))
            }
            Spacer(minLength: 0)
            Button {
                onRemove(block)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary.opacity(0.55))
                    .frame(width: 22, height: 22)
                    .background(Theme.textPrimary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(block.title) from the plan")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}
