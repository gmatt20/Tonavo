import Foundation

/// What the server reports after actually applying (or rejecting) a
/// previously-pending action — see server/app/routes/actions.py.
struct ConfirmResultDTO: Decodable {
    let status: String
    let reason: String?
}

private struct ConfirmPayload: Encodable {
    let action: [String: JSONValue]
}

enum ActionsAPI {
    /// Hands a `needs_confirmation` action straight back to the server,
    /// unchanged, once the user has explicitly approved it — the only path
    /// that applies a destructive or ambiguous action.
    static func confirm(_ action: [String: JSONValue], accessToken: String) async throws -> ConfirmResultDTO {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("actions/confirm"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(ConfirmPayload(action: action))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONDecoder().decode(ConfirmResultDTO.self, from: data)
    }
}
