/// Builds the "You said" text as speech-to-text streams it. Deepgram reports
/// a sentence in segments: an interim guess that keeps being replaced, then a
/// final once it settles, then the next segment after a pause. Showing only
/// the latest message drops everything before the pause.
struct TranscriptAccumulator {
    private var finals: [String] = []
    private var interim = ""

    var text: String {
        (finals + [interim]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    mutating func receive(_ segment: String, isFinal: Bool) {
        if isFinal {
            finals.append(segment)
            interim = ""
        } else {
            interim = segment
        }
    }
}
