import Foundation
import Testing
@testable import TonavoApp

/// The reply as the agent sends it now: a one-line headline, optional details,
/// sources, memory, and suggestions carrying a preview and a label. The
/// proposed result below is the server's own output (AgentSession.propose_changes).
struct AssistantReplyContractTests {
    private func decode(_ json: String) throws -> ActionsMessage {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ActionsMessage.self, from: Data(json.utf8))
    }

    private let researchReply = """
    {
     "type": "actions", "transcript": "find AI meetups that fit my week",
     "reply": "Found an AI meetup Wednesday evening.", "headline": "Found an AI meetup Wednesday evening.",
     "details": "It's in Irvine, after your last class.",
     "sources": [{"url": "https://example.com/ai-meetup", "title": "AI Agents Meetup"}],
     "memory": {"remember": ["Into AI agents"], "forget": []},
     "actions": [{"action": {"type": "create_event", "confidence": 1.0, "ambiguous": false, "ambiguity_reason": null,
       "is_destructive": false, "event": {"title": "AI Agents Meetup", "start": "2026-11-18T18:30:00-08:00",
       "end": "2026-11-18T20:30:00-08:00", "recurrence": null, "color_id": null, "attendees": null,
       "location": "Irvine, CA", "description": null}},
       "status": "proposed", "reason": null,
       "preview": {"title": "AI Agents Meetup", "start": "2026-11-18T18:30:00-08:00", "end": "2026-11-18T20:30:00-08:00"},
       "label": "Add 'AI Agents Meetup' · Wed Nov 18, 6:30 PM–8:30 PM"}]
    }
    """

    @Test func theHeadlineDetailsSourcesAndMemoryAllArrive() throws {
        let message = try decode(researchReply)
        #expect(message.headlineText == "Found an AI meetup Wednesday evening.")
        #expect(message.details == "It's in Irvine, after your last class.")
        #expect(message.sources?.map(\.title) == ["AI Agents Meetup"])
        #expect(message.memory?.remember == ["Into AI agents"])
    }

    @Test func aSuggestionCarriesWhereItWouldGoAndHowToDescribeIt() throws {
        let message = try decode(researchReply)
        let proposal = try #require(message.proposals.first)
        #expect(proposal.preview?.title == "AI Agents Meetup")
        #expect(proposal.preview.map { $0.end.timeIntervalSince($0.start) } == 7200)
        #expect(changeCardLabel(proposal) == "Add 'AI Agents Meetup' · Wed Nov 18, 6:30 PM–8:30 PM")
    }

    @Test func anOlderServerWithoutAHeadlineStillShowsItsReply() throws {
        let message = try decode(#"{"type": "actions", "transcript": "hi", "reply": "Hello.", "actions": []}"#)
        #expect(message.headlineText == "Hello.")
        #expect(message.proposals.isEmpty && message.sources == nil)
    }

    @Test func theHandshakeSendsWhatTheAppRemembers() throws {
        let handshake = VoiceSessionHandshake(
            accessToken: "token", speakReplies: false, timezone: "UTC", conversation: [], profile: ["Lives in Irvine"]
        )
        let payload = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(handshake)) as? [String: Any])
        #expect(payload["profile"] as? [String] == ["Lives in Irvine"])
    }
}
