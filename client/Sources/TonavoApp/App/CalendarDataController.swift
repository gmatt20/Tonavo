import Foundation

/// Keeps the calendar on screen answered from memory: it paints whatever the
/// store already knows the moment the window changes, and fetches what is
/// missing or stale behind it — the month on screen first, then the months
/// around it — so navigating never waits on the network.
///
/// The fetch itself is injected, so the policy can be exercised without one.
@MainActor
final class CalendarDataController {
    typealias MonthFetcher = @MainActor (_ start: Date, _ end: Date) async throws -> [CalendarEventDTO]

    /// How many months either side of the one on screen are kept ready.
    private static let prefetchRadius = 2
    /// How long a month the user is looking at is trusted before it is read
    /// again, and how long one that is only being kept ready is.
    private static let visibleFreshness: TimeInterval = 60
    private static let nearbyFreshness: TimeInterval = 600

    private let appState: AppState
    private let store: CalendarEventStore
    private let fetchMonth: MonthFetcher
    private let currentGeneration: () -> UUID
    private let retryDelay: Duration
    /// Months being fetched right now, so a month is never requested twice at once.
    private var inFlight: Set<MonthKey> = []
    private var retryTask: Task<Void, Never>?

    /// - Parameter currentGeneration: changes whenever the account does; a
    ///   fetch that finishes under an older one is discarded.
    init(
        appState: AppState, store: CalendarEventStore, currentGeneration: @escaping () -> UUID,
        retryDelay: Duration, fetchMonth: @escaping MonthFetcher
    ) {
        self.appState = appState
        self.store = store
        self.currentGeneration = currentGeneration
        self.retryDelay = retryDelay
        self.fetchMonth = fetchMonth
    }

    // MARK: - Showing

    /// Shows [start, end) in `mode`. This is the single place that keeps
    /// `appState.focusWindowStart`/`End` and `calendarViewMode` (the shared
    /// source of truth with the agent) in step with the events shown.
    func show(start: Date, end: Date, mode: CalendarViewMode) {
        appState.focusWindowStart = start
        appState.focusWindowEnd = end
        appState.calendarViewMode = mode
        refreshIfNeeded()
    }

    /// Events changed on Google's side (a command, an undo, a confirmed
    /// action): keep what is on screen, but read every month again.
    func calendarDidChange() {
        invalidate()
        refreshIfNeeded()
    }

    /// Shows an event the moment it is made, before the server has confirmed it.
    func addProvisional(_ event: CalendarEventDTO) {
        store.insertProvisional(event)
        paint()
    }

    /// Takes a provisional event back off the grid, when booking it failed.
    func removeProvisional(id: String) {
        store.removeProvisional(id: id)
        paint()
    }

    /// Marks everything stored as due for a fresh read, without removing it.
    func invalidate() {
        store.invalidateAll()
    }

    /// Account removed or switched: forget everything.
    func clear() {
        store.clear()
        inFlight = []
        retryTask?.cancel()
        retryTask = nil
        appState.calendarSyncFailed = false
    }

    // MARK: - Fetching

    /// Paints from the store, then fetches every month that is missing or
    /// stale: the ones on screen and today's first, then those around them,
    /// nearest first.
    func refreshIfNeeded() {
        paint()
        guard appState.isSignedIn else { return }
        let visible = store.months(from: appState.focusWindowStart, to: appState.focusWindowEnd)
        let todayKey = store.key(for: Date())
        let nearby = store.months(around: store.key(for: appState.focusAnchor), radius: Self.prefetchRadius)
        var seen = Set<MonthKey>()
        for key in visible + [todayKey] + nearby where seen.insert(key).inserted {
            let isVisible = visible.contains(key) || key == todayKey
            let freshness = isVisible ? Self.visibleFreshness : Self.nearbyFreshness
            if !inFlight.contains(key), !store.isFresh(key, within: freshness) { fetch(key) }
        }
        paint()
    }

    private func fetch(_ key: MonthKey) {
        inFlight.insert(key)
        let generation = currentGeneration()
        let span = store.interval(of: key)
        Task { [weak self] in
            guard let self else { return }
            // Only a real success may be stored — a failed fetch must never
            // be mistaken for "this month has no events."
            var events: [CalendarEventDTO]?
            var failed = false
            do {
                events = try await self.fetchMonth(span.start, span.end)
            } catch is CancellationError {
                // Not signed in: nothing to fetch, and nothing to report.
            } catch {
                failed = true
            }
            self.inFlight.remove(key)
            guard self.currentGeneration() == generation else { return }
            if let events {
                self.store.store(events, for: key)
                self.appState.calendarSyncFailed = false
            } else if failed {
                self.appState.calendarSyncFailed = true
                self.scheduleRetry()
            }
            self.paint()
        }
    }

    /// After a failure, try again on its own rather than waiting for the user
    /// to navigate — one pending retry at a time.
    private func scheduleRetry() {
        guard retryTask == nil else { return }
        retryTask = Task { [weak self, retryDelay] in
            try? await Task.sleep(for: retryDelay)
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            self.refreshIfNeeded()
        }
    }

    /// Paints the grid and today's strip from the store.
    private func paint() {
        appState.previewEvents = store.events(from: appState.focusWindowStart, to: appState.focusWindowEnd)
        let today = CalendarViewMode.day.window(containing: Date())
        appState.todayEvents = store.events(from: today.start, to: today.end)
        // "Loading" only while something the user is looking at is genuinely
        // absent and on its way — never as a standing spinner after a failure.
        appState.isLoadingCalendar = store
            .months(from: appState.focusWindowStart, to: appState.focusWindowEnd)
            .contains { !store.has($0) && inFlight.contains($0) }
    }
}
