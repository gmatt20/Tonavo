import Foundation

/// Mirrors what the server returns for one row of the persisted history —
/// see server/app/history/store.py's _decode_row. Content fields arrive
/// already decrypted; the server is the only thing that ever holds the key.
struct HistoryEntryDTO: Decodable {
    let id: String
    let createdAt: Date
    let transcript: String
    let summary: String
    let isError: Bool
    let undo: [[String: JSONValue]]
    let undoDirection: String
    /// Groups this entry with the rest of its widget session — see
    /// db/history_entries.sql. Absent on anything persisted before this
    /// field existed, or outside any active conversation.
    let conversationID: String?

    enum CodingKeys: String, CodingKey {
        case id, transcript, summary, undo
        case createdAt = "created_at"
        case isError = "is_error"
        case undoDirection = "undo_direction"
        case conversationID = "conversation_id"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        transcript = try container.decode(String.self, forKey: .transcript)
        summary = try container.decode(String.self, forKey: .summary)
        isError = try container.decode(Bool.self, forKey: .isError)
        undo = try container.decode([[String: JSONValue]].self, forKey: .undo)
        undoDirection = try container.decode(String.self, forKey: .undoDirection)
        conversationID = try container.decodeIfPresent(String.self, forKey: .conversationID)

        let raw = try container.decode(String.self, forKey: .createdAt)
        createdAt = Self.parseDate(raw) ?? Date()
    }

    /// Supabase's timestamptz serializes with fractional seconds
    /// ("2026-10-24T20:59:17.327922+00:00"), which a plain
    /// ISO8601DateFormatter can't parse — it only handles whole seconds.
    private static func parseDate(_ raw: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: raw) { return date }
        return ISO8601DateFormatter().date(from: raw)
    }
}
