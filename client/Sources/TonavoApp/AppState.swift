import Foundation

/// Shared state the menu bar and the dashboard window both read from, so
/// sign-in status and session history each have exactly one source of truth.
@MainActor
final class AppState: ObservableObject {
    @Published var isSignedIn = false
    @Published var history: [HistoryEntry] = []
}

struct HistoryEntry: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let transcript: String
    let summary: String
    let isError: Bool
}
