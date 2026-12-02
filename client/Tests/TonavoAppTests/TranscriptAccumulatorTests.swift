import Testing
@testable import TonavoApp

struct TranscriptAccumulatorTests {
    @Test func startsEmpty() {
        #expect(TranscriptAccumulator().text == "")
    }

    @Test func anInterimGuessIsReplacedByTheNextOne() {
        var transcript = TranscriptAccumulator()
        transcript.receive("schedule", isFinal: false)
        transcript.receive("schedule push pull", isFinal: false)
        #expect(transcript.text == "schedule push pull")
    }

    @Test func aFinalIsKeptWhenSpeechContinuesAfterAPause() {
        var transcript = TranscriptAccumulator()
        transcript.receive("Schedule push pull legs Monday through Saturday.", isFinal: true)
        transcript.receive("4PM", isFinal: false)
        #expect(transcript.text == "Schedule push pull legs Monday through Saturday. 4PM")

        transcript.receive("4PM for one hour.", isFinal: true)
        #expect(transcript.text == "Schedule push pull legs Monday through Saturday. 4PM for one hour.")
    }

    @Test func aFinalClearsTheInterimItReplaces() {
        var transcript = TranscriptAccumulator()
        transcript.receive("hello wor", isFinal: false)
        transcript.receive("Hello world.", isFinal: true)
        #expect(transcript.text == "Hello world.")
    }
}
