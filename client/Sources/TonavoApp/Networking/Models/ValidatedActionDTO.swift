import Foundation

/// Mirrors the server's typed action vocabulary (app/schemas/actions.py).
/// The client never constructs actions — it only renders what the server validated.
struct ValidatedActionDTO: Decodable {
    let action: [String: JSONValue]
    let status: String
    let reason: String?
    /// Present only when `status == "applied"` — the inverse operation,
    /// opaque to the client, handed straight back to POST /actions/undo if
    /// the user taps Undo. See server/app/schemas/undo.py.
    let undo: [String: JSONValue]?
    /// Present only for a find_free_time action that found something open
    /// — real candidate times, for the Dashboard to highlight.
    let candidateSlots: [CandidateSlotDTO]?
    /// Present only for a plan_week action: the concrete blocks the planner
    /// proposed, which the server attaches to the action itself.
    let proposedBlocks: [ProposedBlockDTO]?
    /// For a proposed change: where it would put the event, to draw on the calendar.
    let preview: ProposedBlockDTO?
    /// One line describing the change, written by the server from what actually ran.
    let label: String?

    /// The same action after the user confirmed or applied it.
    func withStatus(_ status: String) -> ValidatedActionDTO {
        ValidatedActionDTO(action: action, status: status, reason: status == "applied" ? nil : reason, undo: undo,
                           candidateSlots: candidateSlots, proposedBlocks: proposedBlocks, preview: preview,
                           label: label)
    }

    enum CodingKeys: String, CodingKey {
        case action, status, reason, undo, preview, label
        case candidateSlots = "candidate_slots"
        case proposedBlocks = "proposed_blocks"
    }
}
