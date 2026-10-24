import Foundation

@MainActor
final class OverlayModel: ObservableObject {
    @Published var state: OverlayState = .idle
    @Published var transcript: String = ""
    /// Live mic RMS while listening, 0...~1; drives the waveform bars.
    @Published var audioLevel: Float = 0
}
