import Foundation

/// A progress update while the server works through a command — "Checking
/// your calendar…", "Looking at today…", "Updating your calendar…",
/// "Responding…" — sent over /ws/voice as the pipeline actually moves
/// through each real step, not a simulated delay.
struct StatusMessage: Decodable {
    let message: String
}
