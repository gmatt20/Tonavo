import Foundation

/// What tapping an entry's Undo button does right now — undoing an undo
/// redoes the original action, in case it turns out it wasn't a mistake
/// after all, so the button keeps working indefinitely rather than
/// disappearing after one use. Raw-valued so it round-trips directly with
/// the server's "undo"/"redo" strings.
enum UndoDirection: String {
    case undo
    case redo
}

/// A line in the Dashboard's journal. Persisted server-side (see
/// HistoryAPI/server/app/routes/history.py) — `id` is the server's row id
/// once an entry has actually been saved there, which is what makes an
/// entry targetable by `AppDelegate.toggleUndo(for:)`.
struct HistoryEntry: Identifiable {
    let id: UUID
    let timestamp: Date
    let transcript: String
    let summary: String
    let isError: Bool
    /// The inverse of whatever this entry's command just did — one entry
    /// per write, in case it touched more than one event. Empty when there
    /// was nothing to undo (a query, a failed command, one still awaiting
    /// confirmation, or one that couldn't be persisted server-side).
    var undo: [[String: JSONValue]] = []
    var undoDirection: UndoDirection = .undo
    /// Groups this entry with the rest of its widget session — see
    /// `AppDelegate`'s `conversation` (`WidgetConversation.id`) and
    /// db/history_entries.sql. Nil for anything outside an active
    /// conversation, or persisted before this field existed — each nil
    /// entry renders as its own single-turn thread rather than being
    /// lumped together with every other nil entry.
    var conversationID: UUID?

    init(
        id: UUID = UUID(), timestamp: Date = Date(), transcript: String, summary: String, isError: Bool,
        undo: [[String: JSONValue]] = [], undoDirection: UndoDirection = .undo, conversationID: UUID? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.transcript = transcript
        self.summary = summary
        self.isError = isError
        self.undo = undo
        self.undoDirection = undoDirection
        self.conversationID = conversationID
    }

    init(dto: HistoryEntryDTO) {
        self.init(
            id: UUID(uuidString: dto.id) ?? UUID(),
            timestamp: dto.createdAt,
            transcript: dto.transcript,
            summary: dto.summary,
            isError: dto.isError,
            undo: dto.undo,
            undoDirection: UndoDirection(rawValue: dto.undoDirection) ?? .undo,
            conversationID: dto.conversationID.flatMap(UUID.init(uuidString:))
        )
    }
}
