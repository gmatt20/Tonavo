import Foundation

/// Shared state the menu bar and the dashboard window both read from, so
/// sign-in status and session history each have exactly one source of truth.
@MainActor
final class AppState: ObservableObject {
    private static let speakRepliesKey = "speakRepliesEnabled"

    @Published var isSignedIn = false
    @Published var history: [HistoryEntry] = []

    /// The date range the Dashboard's calendar preview is currently showing
    /// — whatever day/week/range the last voice command was actually about,
    /// defaulting to today before any command has been given.
    @Published var focusWindowStart: Date = Calendar.current.startOfDay(for: Date())
    @Published var focusWindowEnd: Date = Calendar.current.date(
        byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())
    ) ?? Date()
    @Published var previewEvents: [CalendarEventDTO] = []

    /// Off by default — opt in rather than silently changing existing
    /// (visual-only) behavior. Persisted so it survives relaunches.
    @Published var speakRepliesEnabled: Bool {
        didSet { UserDefaults.standard.set(speakRepliesEnabled, forKey: Self.speakRepliesKey) }
    }

    init() {
        speakRepliesEnabled = UserDefaults.standard.bool(forKey: Self.speakRepliesKey)
    }
}
