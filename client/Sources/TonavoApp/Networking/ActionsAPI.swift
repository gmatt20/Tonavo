import Foundation

/// What the server reports after actually applying (or rejecting) a
/// previously-pending action — see server/app/routes/actions.py.
struct ConfirmResultDTO: Decodable {
    let status: String
    let reason: String?
    /// Present only when `status == "applied"` — see `ValidatedActionDTO.undo`.
    let undo: [String: JSONValue]?
}

private struct ConfirmPayload: Encodable {
    let action: [String: JSONValue]
    /// The user's zone. The action carries only a numeric offset after its
    /// round trip through JSON, and a repeating event needs a zone *name*.
    let timezone: String
}


private struct ApplyPlanPayload: Encodable {
    struct Block: Encodable {
        let title: String
        let start: Date
        let end: Date
    }

    let blocks: [Block]
}

/// What the server reports after reversing a previously applied action —
/// see server/app/routes/actions.py's POST /actions/undo.
struct UndoResultDTO: Decodable {
    let status: String
    let reason: String?
    /// Present only when `status == "applied"` — the inverse of *this*
    /// undo, i.e. what redoes the original action.
    let undo: [String: JSONValue]?
}

private struct UndoPayload: Encodable {
    let undo: [String: JSONValue]
}

enum ActionsAPI {
    /// Hands a `needs_confirmation` action straight back to the server,
    /// unchanged, once the user has explicitly approved it — the only path
    /// that applies a destructive or ambiguous action.
    static func confirm(
        _ action: [String: JSONValue], accessToken: String, timeZoneIdentifier: String
    ) async throws -> ConfirmResultDTO {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("actions/confirm"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(ConfirmPayload(action: action, timezone: timeZoneIdentifier))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONDecoder().decode(ConfirmResultDTO.self, from: data)
    }

    /// Books a whole proposed week as one unit — see
    /// server/app/routes/actions.py's POST /actions/apply-plan. Returns the
    /// single undo that removes every block it created.
    static func applyPlan(_ blocks: [ProposedBlockDTO], accessToken: String) async throws -> ConfirmResultDTO {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("actions/apply-plan"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        request.httpBody = try encoder.encode(ApplyPlanPayload(
            blocks: blocks.map { ApplyPlanPayload.Block(title: $0.title, start: $0.start, end: $0.end) }
        ))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONDecoder().decode(ConfirmResultDTO.self, from: data)
    }

    /// Hands an `undo` payload straight back to the server, unchanged — see
    /// `ValidatedActionDTO.undo`, captured from a just-applied action.
    static func undo(_ undo: [String: JSONValue], accessToken: String) async throws -> UndoResultDTO {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("actions/undo"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(UndoPayload(undo: undo))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONDecoder().decode(UndoResultDTO.self, from: data)
    }
}
