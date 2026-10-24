import Foundation

/// Actual execution status, kept separate from the assistant's optimistic reply.
/// Only the resulting event ID is retained from the returned inverse payload.
struct ConversationOutcome: Codable, Sendable {
    let action: [String: JSONValue]
    let status: String
    let reason: String?
    let eventID: JSONValue?

    init(action: [String: JSONValue], status: String, reason: String?, undo: [String: JSONValue]?) {
        self.action = action
        self.status = status
        self.reason = reason
        eventID = status == "applied" ? (undo?["event_id"] ?? action["event_id"]) : action["event_id"]
    }

    enum CodingKeys: String, CodingKey {
        case action, status, reason
        case eventID = "event_id"
    }
}
