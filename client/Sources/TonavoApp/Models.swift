import Foundation

/// Mirrors the server's typed action vocabulary (app/schemas/actions.py).
/// The client never constructs actions — it only renders what the server validated.
struct ValidatedActionDTO: Decodable {
    let action: [String: JSONValue]
    let status: String
    let reason: String?
}

struct ActionsMessage: Decodable {
    let type: String
    let transcript: String
    let actions: [ValidatedActionDTO]
}

struct TranscriptMessage: Decodable {
    let type: String
    let text: String
    let isFinal: Bool

    enum CodingKeys: String, CodingKey {
        case type, text
        case isFinal = "is_final"
    }
}

struct ErrorMessage: Decodable {
    let type: String
    let message: String
}

/// Minimal dynamic JSON box so the client can display action fields without
/// re-declaring every action variant's shape from the server schema.
enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let v = try? container.decode(String.self) { self = .string(v) }
        else if let v = try? container.decode(Double.self) { self = .number(v) }
        else if let v = try? container.decode(Bool.self) { self = .bool(v) }
        else if let v = try? container.decode([String: JSONValue].self) { self = .object(v) }
        else if let v = try? container.decode([JSONValue].self) { self = .array(v) }
        else { self = .null }
    }
}
