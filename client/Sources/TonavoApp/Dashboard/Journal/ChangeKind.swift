import Foundation

/// What kind of change one entry represents, derived from the *inverse* of
/// its undo payload — an undo's own type tells you exactly what the forward
/// action was (see server/app/calendar/google_calendar.py's apply()):
/// undoing a create is always `delete_event`, undoing an update is
/// `update_event`, undoing a delete is `restore_event`. An error always
/// wins regardless of undo state; an empty undo with no error means a
/// read-only answer (query_schedule, find_free_time, anything with nothing
/// to undo).
func changeKind(for entry: HistoryEntry) -> (label: String, symbolName: String) {
    if entry.isError { return ("Failed", "exclamationmark.triangle") }
    guard let firstUndo = entry.undo.first, case .string(let undoType)? = firstUndo["type"] else {
        return ("Answered", "checkmark")
    }
    switch undoType {
    case "delete_event", "delete_plan": return ("Created", "plus")
    case "update_event": return ("Moved", "arrow.right")
    case "restore_event", "restore_plan": return ("Deleted", "trash")
    default: return ("Changed", "pencil")
    }
}
