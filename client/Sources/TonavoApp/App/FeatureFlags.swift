import Foundation

/// Switches for things built but not shipped. Flipping one back on needs no
/// other change: the code behind it is still here.
enum FeatureFlags {
    /// Tonavo's replies read aloud. Off: speech goes in, results come back on
    /// screen. The setting is hidden, no audio is requested from the server,
    /// and none is played.
    static let spokenReplies = false
}
