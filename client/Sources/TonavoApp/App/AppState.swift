import Foundation

/// Shared state the menu bar and the dashboard window both read from, so
/// sign-in status and session history each have exactly one source of truth.
@MainActor
final class AppState: ObservableObject {
    private static let speakRepliesKey = "speakRepliesEnabled"
    private static let selectedMicrophoneUIDKey = "selectedMicrophoneUID"
    private static let timeZoneOverrideKey = "timeZoneOverride"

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

    /// The Core Audio device UID the user explicitly picked in Settings, if
    /// any — `nil` means "no preference," which `AudioCapture` treats as
    /// "use the built-in mic," never a Bluetooth device by default. Stored
    /// by UID, not Core Audio's numeric device id, since that id isn't
    /// stable across reboots/reconnects.
    @Published var selectedMicrophoneUID: String? {
        didSet { UserDefaults.standard.set(selectedMicrophoneUID, forKey: Self.selectedMicrophoneUIDKey) }
    }

    /// An explicit IANA timezone the user picked in Settings, if any — `nil`
    /// (the default) means auto-detect from the system every time, which is
    /// what `effectiveTimeZoneIdentifier` does. The server needs to resolve
    /// "Thursday" and decide what weekday a timestamp falls on in the
    /// user's *actual* timezone, not UTC or a guess.
    @Published var timeZoneOverride: String? {
        didSet { UserDefaults.standard.set(timeZoneOverride, forKey: Self.timeZoneOverrideKey) }
    }

    /// What's actually sent to the server with every command.
    var effectiveTimeZoneIdentifier: String {
        timeZoneOverride ?? TimeZone.autoupdatingCurrent.identifier
    }

    /// Device preferences remain available after sign-out; account content
    /// must disappear immediately, including cached calendar and history.
    func clearAccountData() {
        isSignedIn = false
        history = []
        previewEvents = []
        focusWindowStart = Calendar.current.startOfDay(for: Date())
        focusWindowEnd = Calendar.current.date(byAdding: .day, value: 1, to: focusWindowStart) ?? Date()
    }

    init() {
        speakRepliesEnabled = UserDefaults.standard.bool(forKey: Self.speakRepliesKey)
        selectedMicrophoneUID = UserDefaults.standard.string(forKey: Self.selectedMicrophoneUIDKey)
        timeZoneOverride = UserDefaults.standard.string(forKey: Self.timeZoneOverrideKey)
    }
}
