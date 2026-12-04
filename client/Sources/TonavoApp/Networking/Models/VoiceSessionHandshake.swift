import Foundation

struct VoiceSessionHandshake: Encodable {
    let accessToken: String
    let speakReplies: Bool
    let timezone: String
    let conversation: [ConversationTurn]
    let calendarView: CalendarViewContext?
    /// What the app remembers about the user.
    let profile: [String]

    init(
        accessToken: String, speakReplies: Bool, timezone: String,
        conversation: [ConversationTurn], calendarView: CalendarViewContext? = nil, profile: [String] = []
    ) {
        self.accessToken = accessToken
        self.speakReplies = speakReplies
        self.timezone = timezone
        self.conversation = conversation
        self.calendarView = calendarView
        self.profile = profile
    }

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case speakReplies = "speak_replies"
        case timezone, conversation, profile
        case calendarView = "calendar_view"
    }
}
