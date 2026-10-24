import Foundation

/// What tapping an entry's Undo button does right now — undoing an undo
/// redoes the original action, in case it turns out it wasn't a mistake
/// after all, so the button keeps working indefinitely rather than
/// disappearing after one use.
enum UndoDirection {
    case undo
    case redo
}

struct HistoryEntry: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let transcript: String
    let summary: String
    let isError: Bool
    /// The inverse of whatever this entry's command just did — one entry
    /// per write, in case it touched more than one event. Empty when there
    /// was nothing to undo (a query, a failed command, one still awaiting
    /// confirmation).
    var undo: [[String: JSONValue]] = []
    var undoDirection: UndoDirection = .undo
}
