import Foundation
import Testing
@testable import TonavoApp

/// What the user sees as they near, and hit, a usage limit. The words are the
/// server's; the client's job is to carry them to the screen unchanged.
struct UsageLimitTests {
    private func decode(_ extra: String) throws -> ActionsMessage {
        let json = """
        {"type": "actions", "transcript": "hi", "reply": "Hello.", "actions": []\(extra)}
        """
        return try JSONDecoder().decode(ActionsMessage.self, from: Data(json.utf8))
    }

    @Test func aWarningIsCarriedThrough() throws {
        let message = try decode(#", "usage_warning": "2 voice commands left today.""#)
        #expect(message.usageWarning == "2 voice commands left today.")
    }

    @Test func noWarningIsTheNormalCase() throws {
        #expect(try decode("").usageWarning == nil)
    }

    @Test func aRateLimitRefusalCarriesTheServersExplanation() {
        let body = Data(#"{"detail": "You're going a little fast. Try again in 5 minutes."}"#.utf8)

        guard case .refused(let message) = ServerAPIError.failure(status: 429, body: body) else {
            Issue.record("expected a refusal")
            return
        }
        #expect(message == "You're going a little fast. Try again in 5 minutes.")
    }

    @Test func aRefusalWithNoReadableExplanationFallsBackToTheStatus() {
        guard case .requestFailed(let status) = ServerAPIError.failure(status: 429, body: Data("<html>".utf8)) else {
            Issue.record("expected a plain failure")
            return
        }
        #expect(status == 429)
    }

    @Test func otherFailuresStayPlainEvenIfTheyHaveADetail() {
        let body = Data(#"{"detail": "Something went wrong understanding that. Try again?"}"#.utf8)

        guard case .requestFailed(let status) = ServerAPIError.failure(status: 500, body: body) else {
            Issue.record("expected a plain failure")
            return
        }
        #expect(status == 500)
    }
}
