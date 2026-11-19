import Testing
@testable import TonavoApp

/// The "you said" card is what makes a mishearing cheap to fix, so it must
/// stay up exactly when Tonavo held something back or asked a question — and
/// must not linger on a clean answer or an error.
struct OverlayTranscriptVisibilityTests {
    private static let listened = "Move my 3pm to Thursday"

    @Test func hiddenWhenNothingWasHeard() {
        #expect(!overlayShowsTranscript(state: .listening, hasPendingConfirmations: false, transcript: ""))
    }

    @Test func shownWhileListening() {
        #expect(overlayShowsTranscript(
            state: .listening, hasPendingConfirmations: false, transcript: Self.listened
        ))
    }

    @Test func shownWhileWorking() {
        #expect(overlayShowsTranscript(
            state: .working, hasPendingConfirmations: false, transcript: Self.listened
        ))
    }

    @Test func hiddenOnACleanAnswer() {
        #expect(!overlayShowsTranscript(
            state: .result(summary: "Moved it to Thursday.", undoable: true),
            hasPendingConfirmations: false,
            transcript: Self.listened
        ))
    }

    @Test func shownWhenAnActionIsHeldForConfirmation() {
        #expect(overlayShowsTranscript(
            state: .result(summary: "That overlaps your standup.", undoable: false),
            hasPendingConfirmations: true,
            transcript: Self.listened
        ))
    }

    @Test func shownWhenTheReplyAsksAQuestion() {
        #expect(overlayShowsTranscript(
            state: .result(summary: "Which 1:1 — Monday at 3 or Thursday at 4?", undoable: false),
            hasPendingConfirmations: false,
            transcript: "Cancel my 1:1 with Sam"
        ))
    }

    @Test func hiddenOnError() {
        #expect(!overlayShowsTranscript(
            state: .error("Something went wrong."),
            hasPendingConfirmations: false,
            transcript: Self.listened
        ))
    }
}
