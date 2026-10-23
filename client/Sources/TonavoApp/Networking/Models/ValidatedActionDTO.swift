import Foundation

/// Mirrors the server's typed action vocabulary (app/schemas/actions.py).
/// The client never constructs actions — it only renders what the server validated.
struct ValidatedActionDTO: Decodable {
    let action: [String: JSONValue]
    let status: String
    let reason: String?
}
