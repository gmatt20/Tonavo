import Foundation

/// Reference context for a follow-up in the same open widget, not journal history.
struct ConversationTurn: Codable, Sendable {
    let kind: String
    let transcript: String
    let reply: String
    let outcomes: [ConversationOutcome]

    init(kind: String = "command", transcript: String, reply: String, outcomes: [ConversationOutcome] = []) {
        self.kind = kind
        self.transcript = transcript
        self.reply = reply
        self.outcomes = outcomes
    }

    init(message: ActionsMessage) {
        self.init(transcript: message.transcript, reply: message.reply, outcomes: message.actions.map {
            ConversationOutcome(action: $0.action, status: $0.status, reason: $0.reason, undo: $0.undo)
        })
    }
}
