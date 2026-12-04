import Foundation

/// The typed equivalent of the voice pipeline — one HTTP round trip through
/// the server's exact same intent-resolution path (POST /commands/text, see
/// server/app/main.py's `_resolve_command`) instead of a WebSocket carrying
/// audio. Used when the user types a command instead of speaking it; the
/// response decodes into the same `ActionsMessage` the voice path produces,
/// so `AppDelegate.present(_:)` handles both identically.
enum TextCommandAPI {
    private struct Payload: Encodable {
        let transcript: String
        let speakReplies: Bool
        let timezone: String
        let conversation: [ConversationTurn]
        let calendarView: CalendarViewContext?
        let profile: [String]

        enum CodingKeys: String, CodingKey {
            case transcript
            case speakReplies = "speak_replies"
            case timezone, conversation, profile
            case calendarView = "calendar_view"
        }
    }

    static func send(
        transcript: String, accessToken: String, speakRepliesEnabled: Bool, timeZoneIdentifier: String,
        conversation: [ConversationTurn], calendarView: CalendarViewContext?, profile: [String] = []
    ) async throws -> ActionsMessage {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("commands/text"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601 // calendarView carries real Date fields.
        request.httpBody = try encoder.encode(
            Payload(
                transcript: transcript, speakReplies: speakRepliesEnabled, timezone: timeZoneIdentifier,
                conversation: conversation, calendarView: calendarView, profile: profile
            )
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.failure(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: data)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601 // ActionsMessage.focusWindow carries real Date fields.
        return try decoder.decode(ActionsMessage.self, from: data)
    }
}
