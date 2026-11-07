import Foundation

/// The Dashboard's conversation journal, persisted server-side — see
/// server/app/routes/history.py. The client never talks to Supabase or
/// holds an encryption key directly; it only ever sees plaintext the
/// server has already decrypted for it, over the same authenticated
/// connection as everything else.
enum HistoryAPI {
    private struct ListResponse: Decodable {
        let entries: [HistoryEntryDTO]
    }

    private struct CreatePayload: Encodable {
        let transcript: String
        let summary: String
        let isError: Bool
        let undo: [[String: JSONValue]]
        let conversationID: String?

        enum CodingKeys: String, CodingKey {
            case transcript, summary, undo
            case isError = "is_error"
            case conversationID = "conversation_id"
        }
    }

    private struct UpdateUndoPayload: Encodable {
        let undo: [[String: JSONValue]]
        let undoDirection: String

        enum CodingKeys: String, CodingKey {
            case undo
            case undoDirection = "undo_direction"
        }
    }

    private static func decoder() -> JSONDecoder {
        JSONDecoder() // HistoryEntryDTO decodes its own date field explicitly.
    }

    static func list(accessToken: String) async throws -> [HistoryEntryDTO] {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("history"))
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try decoder().decode(ListResponse.self, from: data).entries
    }

    /// Persists one completed command (or confirm batch) as a new entry —
    /// called once the full picture (reply, applied/failed status, any
    /// undo payloads) is known, not per individual calendar operation.
    static func create(
        transcript: String, summary: String, isError: Bool, undo: [[String: JSONValue]],
        conversationID: UUID? = nil, accessToken: String
    ) async throws -> HistoryEntryDTO {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("history"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(
            CreatePayload(
                transcript: transcript, summary: summary, isError: isError, undo: undo,
                conversationID: conversationID?.uuidString
            )
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try decoder().decode(HistoryEntryDTO.self, from: data)
    }

    /// Overwrites an entry's undo state after a toggleUndo pass finishes —
    /// called once per tap, with the final aggregated redo payload, not
    /// once per individual undo call within that tap.
    static func updateUndo(
        entryID: String, undo: [[String: JSONValue]], direction: String, accessToken: String
    ) async throws -> HistoryEntryDTO {
        var request = URLRequest(
            url: ServerConfig.httpBaseURL.appendingPathComponent("history/\(entryID)")
        )
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(UpdateUndoPayload(undo: undo, undoDirection: direction))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try decoder().decode(HistoryEntryDTO.self, from: data)
    }

    static func delete(entryID: String, accessToken: String) async throws {
        var request = URLRequest(
            url: ServerConfig.httpBaseURL.appendingPathComponent("history/\(entryID)")
        )
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
    }

    static func clear(accessToken: String) async throws {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("history"))
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
    }
}
