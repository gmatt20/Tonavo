import Foundation

/// Actual execution status, kept separate from the assistant's optimistic reply.
/// An applied change keeps its inverse, so "put it back" by voice can restore
/// exactly what was there instead of re-creating it from memory.
struct ConversationOutcome: Codable, Sendable {
    let action: [String: JSONValue]
    let status: String
    let reason: String?
    let eventID: JSONValue?
    let undo: [String: JSONValue]?

    init(action: [String: JSONValue], status: String, reason: String?, undo: [String: JSONValue]?) {
        self.action = action
        self.status = status
        self.reason = reason
        eventID = status == "applied" ? (undo?["event_id"] ?? action["event_id"]) : action["event_id"]
        self.undo = status == "applied" ? undo : nil
    }

    enum CodingKeys: String, CodingKey {
        case action, status, reason, undo
        case eventID = "event_id"
    }
}
