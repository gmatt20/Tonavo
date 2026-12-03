import Foundation
import Testing
@testable import TonavoApp

struct WidgetConversationTests {
    @Test func keepsFollowupsAcrossCommandsAndClearsOnDismissal() {
        var conversation = WidgetConversation()
        conversation.activate()
        let firstID = conversation.id
        conversation.append(ConversationTurn(transcript: "Book coffee tomorrow", reply: "At what time?"), conversationID: firstID)
        conversation.activate() // continuing or interrupting the open widget
        #expect(conversation.id == firstID)
        #expect(conversation.turns.count == 1)
        conversation.reset() // closing the widget
        conversation.activate()
        #expect(conversation.id != firstID)
        #expect(conversation.turns.isEmpty)
        conversation.append(ConversationTurn(transcript: "Stale reply", reply: "Done"), conversationID: firstID)
        #expect(conversation.turns.isEmpty)
    }

    @Test func lateButtonResultsCannotRepopulateClosedWidget() {
        var conversation = WidgetConversation()
        conversation.activate()
        let oldID = conversation.id
        conversation.reset()
        conversation.append(ConversationTurn(kind: "confirmation", transcript: "Confirmed", reply: "Done"), conversationID: oldID)
        #expect(conversation.turns.isEmpty)
        #expect(!conversation.isActive)
    }

    @Test func retainsNewestSixTurnsAndBoundsMultibytePayload() throws {
        var conversation = WidgetConversation()
        conversation.activate()
        for index in 0..<10 {
            conversation.append(ConversationTurn(transcript: "Command \(index)", reply: "Done"), conversationID: conversation.id)
        }
        #expect(conversation.turns.count == 6)
        #expect(conversation.turns.first?.transcript == "Command 4")
        for _ in 0..<6 {
            conversation.append(ConversationTurn(
                transcript: String(repeating: "日", count: 1300), reply: String(repeating: "日", count: 1300)
            ), conversationID: conversation.id)
        }
        #expect(try JSONEncoder().encode(conversation.turns).count <= WidgetConversation.maximumBytes)
        #expect(!conversation.turns.isEmpty)
        #expect(conversation.turns.count < 6)
    }

    @Test func wireFormatIncludesRealCreatedEventIDAndFailureStatus() throws {
        let json = #"{"type":"actions","transcript":"Book coffee","reply":"Booked.","actions":[{"action":{"type":"create_event","confidence":0.99},"status":"applied","undo":{"type":"delete_event","event_id":"coffee-123"}},{"action":{"type":"delete_event","event_id":"other"},"status":"needs_confirmation","reason":"Confirm deletion"}]}"#
        let message = try JSONDecoder().decode(ActionsMessage.self, from: Data(json.utf8))
        let handshake = VoiceSessionHandshake(
            accessToken: "token", speakReplies: false, timezone: "America/Los_Angeles",
            conversation: [ConversationTurn(message: message)]
        )
        let encoded = try JSONEncoder().encode(handshake)
        let payload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let turns = try #require(payload["conversation"] as? [[String: Any]])
        let outcomes = try #require(turns.first?["outcomes"] as? [[String: Any]])
        #expect(outcomes[0]["event_id"] as? String == "coffee-123")
        #expect(outcomes[1]["status"] as? String == "needs_confirmation")
        // An applied change carries its inverse so it can be put back by voice;
        // a held one has nothing to undo.
        #expect((outcomes[0]["undo"] as? [String: Any])?["event_id"] as? String == "coffee-123")
        #expect(outcomes[1]["undo"] == nil)
        #expect(payload["access_token"] as? String == "token")
    }

    @Test func handshakeOmitsCalendarViewByDefaultAndEncodesItWhenGiven() throws {
        let withoutView = VoiceSessionHandshake(
            accessToken: "token", speakReplies: false, timezone: "UTC", conversation: []
        )
        let withoutViewPayload = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(withoutView)) as? [String: Any]
        )
        #expect(withoutViewPayload["calendar_view"] == nil)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let withView = VoiceSessionHandshake(
            accessToken: "token", speakReplies: false, timezone: "UTC", conversation: [],
            calendarView: CalendarViewContext(mode: .week, windowStart: start, windowEnd: start.addingTimeInterval(604_800))
        )
        let withViewPayload = try #require(
            JSONSerialization.jsonObject(with: encoder.encode(withView)) as? [String: Any]
        )
        let view = try #require(withViewPayload["calendar_view"] as? [String: Any])
        #expect(view["mode"] as? String == "week")
        #expect(view["window_start"] as? String == "2001-01-01T00:00:00Z")
    }
}
