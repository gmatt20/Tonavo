import Foundation

/// Shared state the menu bar and the dashboard window both read from, so
/// sign-in status and session history each have exactly one source of truth.
@MainActor
final class AppState: ObservableObject {
    private static let speakRepliesKey = "speakRepliesEnabled"

    @Published var isSignedIn = false
    @Published var history: [HistoryEntry] = []

    /// Off by default — opt in rather than silently changing existing
    /// (visual-only) behavior. Persisted so it survives relaunches.
    @Published var speakRepliesEnabled: Bool {
        didSet { UserDefaults.standard.set(speakRepliesEnabled, forKey: Self.speakRepliesKey) }
    }

    init() {
        speakRepliesEnabled = UserDefaults.standard.bool(forKey: Self.speakRepliesKey)
    }
}

struct HistoryEntry: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let transcript: String
    let summary: String
    let isError: Bool
}
