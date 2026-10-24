import Foundation

/// Only an actual, current voice response can unlock completion. Navigation
/// and widget dismissal never fabricate success or borrow journal history.
@MainActor
final class FirstConversationModel: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var reply = ""
    @Published private(set) var errorMessage: String?
    @Published private(set) var canComplete = false
    private var attemptID: UUID?

    func beginAttempt() -> UUID {
        reset()
        let id = UUID()
        attemptID = id
        return id
    }

    func receive(_ message: ActionsMessage, attemptID: UUID) {
        guard self.attemptID == attemptID else { return }
        transcript = message.transcript
        reply = message.reply
        // An answer directly from calendar context may have no actions.
        // Writes, confirmations, and rejected/failed queries are not a
        // successful schedule check for this guided step.
        let readOnlySuccess = message.actions.allSatisfy { result in
            guard case .string(let type) = result.action["type"] else { return false }
            return result.status == "ok" && ["query_schedule", "find_free_time"].contains(type)
        }
        canComplete = readOnlySuccess
            && !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        errorMessage = canComplete ? nil : "For setup, try asking what’s on your calendar tomorrow."
    }

    func fail(_ message: String, attemptID: UUID) {
        guard self.attemptID == attemptID, !canComplete else { return }
        errorMessage = message
        canComplete = false
    }

    func reset() {
        attemptID = nil
        transcript = ""
        reply = ""
        errorMessage = nil
        canComplete = false
    }
}
