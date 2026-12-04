import Foundation

@MainActor
final class OverlayModel: ObservableObject {
    @Published var shortcut: VoiceShortcut = .rightOption
    @Published var state: OverlayState = .idle
    /// What the user said or typed for the command in progress. Not shown —
    /// the journal records it — because speech arrives in cut-off pieces.
    @Published var transcript: String = ""
    /// Whether Tonavo is still holding earlier turns of this conversation —
    /// what makes the compose state read as "Paused" rather than a fresh start.
    @Published var hasConversationContext = false
    /// What the user has typed into the pop-up and not yet sent.
    @Published var draft: String = ""
    /// Changes whenever the pop-up should take keyboard focus, even if its state didn't change.
    @Published var inputFocusToken = UUID()
    /// What Tonavo is actually doing right now while `.working` — "Checking
    /// your calendar…", "Looking at today…", "Updating your calendar…" —
    /// reported live by the server as it moves through each real step.
    /// Resets to a plain default the moment a new recording is sent off.
    @Published var workingStatus: String = "Thinking…"
    /// Live per-bar level, 0...~1 each — mic input while listening, TTS
    /// playback while speaking (never both; one stops before the other
    /// starts). Drives the waveform bars.
    @Published var audioLevels: [Float] = Array(repeating: 0, count: AudioCapture.levelBandCount)
    /// True while Tonavo's own spoken reply is playing.
    @Published var isSpeaking: Bool = false
    /// Actions the server flagged needs_confirmation — destructive or
    /// ambiguous, so it refused to apply them on its own. Non-empty exactly
    /// when the Confirm button should be showing.
    @Published var pendingConfirmations: [[String: JSONValue]] = []
    /// The inverse of whatever tapping the overlay's Undo button does right
    /// now — one entry per write, in case it touched more than one event.
    /// Non-empty exactly when the button should be showing. Mirrors
    /// whichever `HistoryEntry` this overlay result corresponds to, kept in
    /// sync by `AppDelegate.toggleUndo(for:)` — undoing an undo redoes the
    /// original action, so this never just empties out after one tap.
    @Published var pendingUndo: [[String: JSONValue]] = []
    /// Whether tapping Undo right now would undo or redo — drives the
    /// button's label.
    @Published var pendingUndoDirection: UndoDirection = .undo
    /// A heads-up that an allowance is nearly spent, shown under the result.
    @Published var usageNote: String?
    /// The reply has more than its one line — details, sources, suggestions,
    /// a plan or openings — so tapping it opens the conversation in the app.
    @Published var hasMore = false
    /// Something in the app is waiting on the user: suggestions to apply, a
    /// plan to accept, an opening to pick.
    @Published var needsReview = false
    /// The user's own timezone, so a slot shows the time they'd actually
    /// turn up at. Mirrors `AppState.effectiveTimeZoneIdentifier`, which
    /// may be an explicit Settings override rather than the system zone.
    @Published var timeZoneIdentifier: String = TimeZone.autoupdatingCurrent.identifier
}
