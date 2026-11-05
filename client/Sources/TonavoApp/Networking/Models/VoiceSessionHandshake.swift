import Foundation

struct VoiceSessionHandshake: Encodable {
    let accessToken: String
    let speakReplies: Bool
    let timezone: String
    let conversation: [ConversationTurn]
    let calendarView: CalendarViewContext?

    init(
        accessToken: String, speakReplies: Bool, timezone: String,
        conversation: [ConversationTurn], calendarView: CalendarViewContext? = nil
    ) {
        self.accessToken = accessToken
        self.speakReplies = speakReplies
        self.timezone = timezone
        self.conversation = conversation
        self.calendarView = calendarView
    }

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case speakReplies = "speak_replies"
        case timezone, conversation
        case calendarView = "calendar_view"
    }
}
