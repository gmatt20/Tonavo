import Foundation

struct VoiceSessionHandshake: Encodable {
    let accessToken: String
    let speakReplies: Bool
    let timezone: String
    let conversation: [ConversationTurn]

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case speakReplies = "speak_replies"
        case timezone, conversation
    }
}
