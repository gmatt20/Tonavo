import Foundation

@MainActor
final class OverlayModel: ObservableObject {
    @Published var state: OverlayState = .idle
    @Published var transcript: String = ""
    /// Live per-bar mic RMS while listening, 0...~1 each; drives the waveform bars.
    @Published var audioLevels: [Float] = Array(repeating: 0, count: AudioCapture.levelBandCount)
}
