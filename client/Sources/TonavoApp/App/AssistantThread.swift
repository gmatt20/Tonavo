import Foundation

/// The conversation the side panel shows: each request and what came back.
///
/// The pill shows one line of the newest entry; everything else — details,
/// sources, the changes made, suggestions to apply — lives here. Filled by
/// `AppDelegate` at the same moments it updates the pill, so the two never
/// disagree. Only the current conversation is kept; past ones are in the
/// Journal.
@MainActor
final class AssistantThread: ObservableObject {
    struct Entry: Identifiable {
        enum Phase: Equatable {
            case working(String)
            case done
            case failed
        }

        let id = UUID()
        let date = Date()
        /// What the user said or typed — filled in live while they speak.
        var said: String
        var phase: Phase
        var headline = ""
        var details: String?
        var sources: [SourceDTO] = []
        /// What this request taught Tonavo about the user, shown so it is never silent.
        var remembered: [String] = []
        var actions: [ValidatedActionDTO] = []
        /// The Journal entry for this request, which carries its Undo.
        var historyEntryID: UUID?

        var proposals: [ValidatedActionDTO] { actions.filter { $0.status == "proposed" } }
        var held: [ValidatedActionDTO] { actions.filter { $0.status == "needs_confirmation" } }
        var changes: [ValidatedActionDTO] { actions.filter { ["applied", "failed", "rejected"].contains($0.status) } }
        var openings: [CandidateSlotDTO] { actions.flatMap { $0.candidateSlots ?? [] } }
        /// A proposed plan's blocks, as trimmed by the user — empty once booked.
        var plannedBlocks: [ProposedBlockDTO] = []
    }

    @Published private(set) var entries: [Entry] = []
    @Published var isPanelOpen = false
    /// The entry to scroll to when the panel opens — set by tapping the pill.
    @Published var focusedEntryID: UUID?
    /// Changes whenever the panel should put the keyboard in its text field.
    @Published private(set) var composeToken = UUID()
    private var conversationID: UUID?

    var latest: Entry? { entries.last }

    /// Starts an entry for a new request. A new conversation starts a new thread.
    func begin(said: String, conversationID: UUID, status: String) -> UUID {
        if conversationID != self.conversationID {
            entries = []
            self.conversationID = conversationID
        }
        let entry = Entry(said: said, phase: .working(status))
        entries.append(entry)
        return entry.id
    }

    func update(_ id: UUID?, said: String) {
        mutate(id) { $0.said = said }
    }

    func update(_ id: UUID?, status: String) {
        mutate(id) { if case .working = $0.phase { $0.phase = .working(status) } }
    }

    func finish(_ id: UUID?, with message: ActionsMessage, failed: Bool) {
        mutate(id) {
            if $0.said.isEmpty { $0.said = message.transcript }
            $0.phase = failed ? .failed : .done
            $0.headline = message.headlineText
            $0.details = message.details
            $0.sources = message.sources ?? []
            $0.remembered = message.memory?.remember ?? []
            $0.actions = message.actions
            $0.plannedBlocks = message.plannedBlocks
        }
    }

    /// Settles an entry the app started itself, like booking an accepted plan.
    func complete(_ id: UUID?, headline: String) {
        mutate(id) {
            $0.phase = .done
            $0.headline = headline
        }
    }

    func removePlanBlock(_ block: ProposedBlockDTO) {
        mutate(latest?.id) { $0.plannedBlocks.removeAll { $0.id == block.id } }
    }

    /// The plan is being booked: its list and Accept button go, so it can't be booked twice.
    func clearPlan() {
        mutate(entries.last { !$0.plannedBlocks.isEmpty }?.id) { $0.plannedBlocks = [] }
    }

    func fail(_ id: UUID?, message: String) {
        mutate(id) {
            $0.phase = .failed
            $0.headline = message
        }
    }

    func attachHistory(_ id: UUID?, historyEntryID: UUID) {
        mutate(id) { $0.historyEntryID = historyEntryID }
    }

    /// Held or proposed actions after the user confirmed or applied them.
    func resolve(_ id: UUID?, results: [(action: [String: JSONValue], status: String)]) {
        mutate(id) { entry in
            for result in results {
                guard let index = entry.actions.firstIndex(where: {
                    ["needs_confirmation", "proposed"].contains($0.status) && $0.action == result.action
                }) else { continue }
                entry.actions[index] = entry.actions[index].withStatus(result.status)
            }
        }
    }

    func toggle() {
        if isPanelOpen { isPanelOpen = false } else { open(focusing: nil) }
    }

    /// Opens the panel ready to type a request.
    func openToType() {
        open(focusing: nil)
        composeToken = UUID()
    }

    func open(focusing id: UUID?) {
        focusedEntryID = id ?? latest?.id
        isPanelOpen = true
    }

    private func mutate(_ id: UUID?, _ change: (inout Entry) -> Void) {
        guard let id, let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
    }
}
