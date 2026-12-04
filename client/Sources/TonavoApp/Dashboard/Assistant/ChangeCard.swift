import SwiftUI

/// One change Tonavo made, is holding for you, or suggests — a card, not a
/// sentence, so what happened to your calendar can be read at a glance.
struct ChangeCard: View {
    let action: ValidatedActionDTO
    /// A button for this card alone ("Apply"), when it can be acted on now.
    var actionTitle: String?
    var onAction: () -> Void = {}

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 16)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(changeCardLabel(action))
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = note {
                    Text(note)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if let actionTitle {
                Button(actionTitle, action: onAction)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(Theme.textPrimary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(tint.opacity(action.status == "proposed" ? 0.5 : 0.15),
                              style: StrokeStyle(lineWidth: 1, dash: action.status == "proposed" ? [4, 3] : []))
        )
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch action.status {
        case "applied": "checkmark.circle.fill"
        case "needs_confirmation": "hand.raised.fill"
        case "proposed": "sparkle"
        default: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch action.status {
        case "applied": Theme.softJade
        case "needs_confirmation", "proposed": Theme.gold
        default: .red
        }
    }

    /// Why it's held or didn't happen; nothing to add for a plain success.
    private var note: String? {
        switch action.status {
        case "applied": nil
        case "proposed": action.reason.map { "Note: \($0)" }
        default: action.reason
        }
    }
}

/// The card's text: the server's label, written from what actually ran — or,
/// from servers without labels, a plain description of the action.
func changeCardLabel(_ action: ValidatedActionDTO) -> String {
    if let label = action.label { return label }
    let type = action.action["type"].flatMap { if case .string(let s) = $0 { s } else { nil } } ?? "change"
    switch type {
    case "create_event", "block_time": return "Added an event"
    case "update_event": return "Changed an event"
    case "delete_event": return "Removed an event"
    default: return "Updated your calendar"
    }
}
