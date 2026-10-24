import Foundation

@MainActor
final class OverlayModel: ObservableObject {
    @Published var state: OverlayState = .idle
    @Published var transcript: String = ""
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
    /// The inverse of whatever the last command just applied — one entry
    /// per write, in case it touched more than one event. Non-empty exactly
    /// when the Undo button should be showing; cleared once tapped, since
    /// there's no undo-the-undo.
    @Published var pendingUndo: [[String: JSONValue]] = []
}
