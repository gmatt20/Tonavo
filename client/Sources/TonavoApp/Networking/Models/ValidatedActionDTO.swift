import Foundation

/// Mirrors the server's typed action vocabulary (app/schemas/actions.py).
/// The client never constructs actions — it only renders what the server validated.
struct ValidatedActionDTO: Decodable {
    let action: [String: JSONValue]
    let status: String
    let reason: String?
    /// Present only when `status == "applied"` — the inverse operation,
    /// opaque to the client, handed straight back to POST /actions/undo if
    /// the user taps Undo. See server/app/schemas/undo.py.
    let undo: [String: JSONValue]?
}
