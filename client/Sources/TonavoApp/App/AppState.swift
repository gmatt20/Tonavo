import Foundation

/// Shared state the menu bar and the dashboard window both read from, so
/// sign-in status and session history each have exactly one source of truth.
@MainActor
final class AppState: ObservableObject {
    private let defaults: UserDefaults
    private static let voiceShortcutKey = "voiceShortcut"
    private static let speakRepliesKey = "speakRepliesEnabled"
    private static let selectedMicrophoneUIDKey = "selectedMicrophoneUID"
    private static let timeZoneOverrideKey = "timeZoneOverride"
    private static let hiddenCalendarIDsKey = "hiddenCalendarIDs"
    private static let rememberedFactsKey = "rememberedFacts"

    var onShortcutChangeRequested: ((VoiceShortcut) throws -> Void)?
    @Published var isRecordingShortcut = false
    @Published var shortcutError: String?
    @Published private(set) var voiceShortcut: VoiceShortcut

    func setShortcut(_ shortcut: VoiceShortcut) throws {
        guard voiceShortcut != shortcut else {
            shortcutError = nil
            return
        }
        do {
            try onShortcutChangeRequested?(shortcut)
            voiceShortcut = shortcut
            defaults.set(shortcut.storageValue, forKey: Self.voiceShortcutKey)
            shortcutError = nil
        } catch {
            shortcutError = error.localizedDescription
            throw error
        }
    }

    /// The current conversation, as the side panel shows it.
    let assistant = AssistantThread()

    @Published var isSignedIn = false
    /// Which of Tonavo's Google permissions are granted — nil until the server
    /// has been asked, so nothing is claimed before it is known.
    @Published var googlePermissions: GooglePermissionsStatus?
    @Published var history: [HistoryEntry] = []

    /// The date range the Dashboard's calendar preview is currently showing
    /// — whatever day/week/range the last voice command was actually about,
    /// or wherever the user last clicked to, defaulting to today before
    /// either has happened. This is the single shared source of truth
    /// between the Dashboard's visual state and what the agent is told is
    /// "currently on screen" (see `AppDelegate`'s `calendar_view` handshake
    /// field) — the two stay in sync because both directions write here.
    @Published var focusWindowStart: Date = Calendar.current.startOfDay(for: Date())
    @Published var focusWindowEnd: Date = Calendar.current.date(
        byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())
    ) ?? Date()
    /// Which grid shape the above window renders as — a deliberate choice
    /// (the Day/Week/Month/Year control), not just derived from however
    /// wide the window happens to be.
    @Published var calendarViewMode: CalendarViewMode = .day
    /// A date safely inside the focus window. The server computes window
    /// edges as exact UTC instants, so reading "which day or month" straight
    /// off an edge is wrong in any timezone west of Greenwich; nudged inward
    /// (by at most half the window) it is not.
    var focusAnchor: Date {
        let nudge = min(43_200, focusWindowEnd.timeIntervalSince(focusWindowStart) / 2)
        return focusWindowStart.addingTimeInterval(nudge)
    }
    @Published var previewEvents: [CalendarEventDTO] = []
    /// True while a month the calendar is showing hasn't arrived yet.
    @Published var isLoadingCalendar = false
    /// True while Tonavo is listening or working on a request — what makes the
    /// mark in the window breathe.
    @Published var isVoiceActive = false
    /// True while fetching the calendar is failing; what shows is the last saved copy.
    @Published var calendarSyncFailed = false
    /// Calendars the user switched off in the sidebar. Their events stay
    /// fetched but are filtered from what the grids and strips show.
    @Published private(set) var hiddenCalendarIDs: Set<String>
    /// Today's real events, independent of whatever window the grid above
    /// is currently showing — a stable anchor for the Dashboard's agenda
    /// strip so a voice-driven "show me next week" never makes today's own
    /// plan disappear from view. Refreshed on the same triggers as
    /// `previewEvents` (launch, sign-in, any applied action, undo/redo).
    @Published var todayEvents: [CalendarEventDTO] = []
    /// Real, computed-from-the-actual-calendar candidate times from the
    /// last find_free_time, if any — the Dashboard highlights these on the
    /// grid instead of the user having to parse exact times out of the
    /// spoken reply. Cleared whenever a new command starts or the overlay
    /// is dismissed, same as pendingUndo/pendingConfirmations.
    @Published var highlightedSlots: [CandidateSlotDTO] = []
    /// Concrete blocks the planner proposed for a plan_week command, drawn as
    /// dashed ghost blocks until the user accepts or dismisses the plan.
    /// Cleared on the same triggers as `highlightedSlots`.
    @Published var proposedBlocks: [ProposedBlockDTO] = []
    /// Where suggested changes would put events — drawn on the calendar until
    /// the user applies or moves past them. Separate from a plan's blocks,
    /// which are booked together by "Add to my calendar".
    @Published var suggestedBlocks: [ProposedBlockDTO] = []

    /// Off by default — opt in rather than silently changing existing
    /// (visual-only) behavior. Persisted so it survives relaunches.
    @Published var speakRepliesEnabled: Bool {
        didSet { defaults.set(speakRepliesEnabled, forKey: Self.speakRepliesKey) }
    }

    /// Whether replies should actually be spoken: the user's choice, and the
    /// feature shipped at all. Everything that asks the server for audio or
    /// plays it goes through this, not the raw setting.
    var wantsSpokenReplies: Bool { FeatureFlags.spokenReplies && speakRepliesEnabled }

    /// What Tonavo remembers about the user — kept on this Mac, sent with every
    /// request, and editable in Settings. Nothing about the user is stored on
    /// the server.
    @Published private(set) var rememberedFacts: [String] = []

    func applyMemory(_ update: MemoryUpdateDTO) {
        let forget = Set(update.forget)
        var facts = rememberedFacts.filter { !forget.contains($0) }
        for fact in update.remember where !facts.contains(fact) { facts.append(fact) }
        setRememberedFacts(facts)
    }

    func forgetFact(_ fact: String) {
        setRememberedFacts(rememberedFacts.filter { $0 != fact })
    }

    private func setRememberedFacts(_ facts: [String]) {
        rememberedFacts = Array(facts.suffix(30))
        defaults.set(rememberedFacts, forKey: Self.rememberedFactsKey)
    }

    /// The Core Audio device UID the user explicitly picked in Settings, if
    /// any — `nil` means "no preference," which `AudioCapture` treats as
    /// "use the built-in mic," never a Bluetooth device by default. Stored
    /// by UID, not Core Audio's numeric device id, since that id isn't
    /// stable across reboots/reconnects.
    @Published var selectedMicrophoneUID: String? {
        didSet { defaults.set(selectedMicrophoneUID, forKey: Self.selectedMicrophoneUIDKey) }
    }

    /// An explicit IANA timezone the user picked in Settings, if any — `nil`
    /// (the default) means auto-detect from the system every time, which is
    /// what `effectiveTimeZoneIdentifier` does. The server needs to resolve
    /// "Thursday" and decide what weekday a timestamp falls on in the
    /// user's *actual* timezone, not UTC or a guess.
    @Published var timeZoneOverride: String? {
        didSet { defaults.set(timeZoneOverride, forKey: Self.timeZoneOverrideKey) }
    }

    var effectiveTimeZone: TimeZone { TimeZone(identifier: effectiveTimeZoneIdentifier) ?? .autoupdatingCurrent }

    /// What's actually sent to the server with every command.
    var effectiveTimeZoneIdentifier: String {
        timeZoneOverride ?? TimeZone.autoupdatingCurrent.identifier
    }

    var calendarSources: [CalendarSource] { CalendarSource.sources(from: previewEvents + todayEvents) }
    var visiblePreviewEvents: [CalendarEventDTO] { visible(previewEvents) }
    var visibleTodayEvents: [CalendarEventDTO] { visible(todayEvents) }

    func toggleCalendar(_ id: String) {
        if hiddenCalendarIDs.contains(id) { hiddenCalendarIDs.remove(id) } else { hiddenCalendarIDs.insert(id) }
        defaults.set(Array(hiddenCalendarIDs), forKey: Self.hiddenCalendarIDsKey)
    }

    private func visible(_ events: [CalendarEventDTO]) -> [CalendarEventDTO] {
        events.filter { event in event.calendarId.map { !hiddenCalendarIDs.contains($0) } ?? true }
    }

    /// Device preferences remain available after sign-out; account content
    /// must disappear immediately, including cached calendar and history.
    func clearAccountData() {
        isSignedIn = false
        googlePermissions = nil
        history = []
        previewEvents = []
        todayEvents = []
        isLoadingCalendar = false
        calendarSyncFailed = false
        highlightedSlots = []
        proposedBlocks = []
        calendarViewMode = .day
        focusWindowStart = Calendar.current.startOfDay(for: Date())
        focusWindowEnd = Calendar.current.date(byAdding: .day, value: 1, to: focusWindowStart) ?? Date()
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        voiceShortcut = VoiceShortcut.restore(defaults.string(forKey: Self.voiceShortcutKey))
        speakRepliesEnabled = defaults.bool(forKey: Self.speakRepliesKey)
        rememberedFacts = defaults.stringArray(forKey: Self.rememberedFactsKey) ?? []
        selectedMicrophoneUID = defaults.string(forKey: Self.selectedMicrophoneUIDKey)
        timeZoneOverride = defaults.string(forKey: Self.timeZoneOverrideKey)
        hiddenCalendarIDs = Set(defaults.stringArray(forKey: Self.hiddenCalendarIDsKey) ?? [])
    }
}
