import Foundation

@MainActor
final class OverlayModel: ObservableObject {
    @Published var state: OverlayState = .idle
    @Published var transcript: String = ""
    /// Live per-bar level, 0...~1 each — mic input while listening, TTS
    /// playback while speaking (never both; one stops before the other
    /// starts). Drives the waveform bars.
    @Published var audioLevels: [Float] = Array(repeating: 0, count: AudioCapture.levelBandCount)
    /// True while Tonavo's own spoken reply is playing.
    @Published var isSpeaking: Bool = false
}
