import Foundation

/// The date range the just-processed command was actually about — every
/// action already carries resolved absolute times, so the server reports
/// the span of them back here instead of the client re-deriving it from
/// whichever action shapes happen to be in play.
struct FocusWindowDTO: Decodable {
    let start: Date
    let end: Date
}

struct ActionsMessage: Decodable {
    let type: String
    let transcript: String
    let actions: [ValidatedActionDTO]
    /// Short spoken/display answer, grounded in the real calendar — what the
    /// model actually said, not a generic "Done". The same as `headline` from
    /// servers that send one.
    let reply: String
    /// One short line, always: what the pill shows.
    let headline: String?
    /// Anything longer — options, reasoning, several parts — shown only in the app.
    let details: String?
    /// Web pages the agent read for this answer.
    let sources: [SourceDTO]?
    /// Facts to remember about the user, or forget.
    let memory: MemoryUpdateDTO?
    /// Absent when the command had nothing with a date attached (e.g. a
    /// delete-only command, or one the model couldn't resolve into actions).
    let focusWindow: FocusWindowDTO?
    /// Only present on a POST /commands/text response with speech enabled
    /// — the websocket path sends the same audio as a separate "speech"
    /// message instead, since it has a persistent connection to use.
    let speechAudioBase64: String?
    /// Concrete blocks the planner proposed for a plan_week command — drawn
    /// as ghost blocks until the user accepts or dismisses the plan.
    let proposedBlocks: [ProposedBlockDTO]?
    /// Present only when the user is close to the end of an allowance — "2
    /// voice commands left today." — so a limit never arrives as a surprise.
    let usageWarning: String?

    /// Every block of a proposed plan, wherever the server put it. The server
    /// attaches them to the plan_week action that produced them; the top-level
    /// field is only read in case a response ever carries them there. Reading
    /// only the top level meant no plan was ever shown.
    /// The one-line answer, from servers old and new.
    var headlineText: String { headline ?? reply }

    /// Changes the agent suggested but didn't make, for the user to apply.
    var proposals: [ValidatedActionDTO] { actions.filter { $0.status == "proposed" } }

    var plannedBlocks: [ProposedBlockDTO] {
        (proposedBlocks ?? []) + actions.flatMap { $0.proposedBlocks ?? [] }
    }

    enum CodingKeys: String, CodingKey {
        case type, transcript, actions, reply, headline, details, sources, memory
        case focusWindow = "focus_window"
        case speechAudioBase64 = "speech_audio_base64"
        case proposedBlocks = "proposed_blocks"
        case usageWarning = "usage_warning"
    }
}
