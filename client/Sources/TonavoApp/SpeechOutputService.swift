import AVFoundation

/// Speaks short confirmation/result text aloud via the server's Deepgram
/// Flux TTS (POST /speak), played locally with AVAudioPlayer. Failures here
/// are non-critical — the visual confirmation has already been shown — so
/// they're swallowed rather than surfaced as a session error.
@MainActor
final class SpeechOutputService: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?

    func speak(_ text: String, accessToken: String) async {
        guard !text.isEmpty else { return }
        guard let audio = try? await fetchAudio(for: text, accessToken: accessToken) else { return }
        guard let player = try? AVAudioPlayer(data: audio) else { return }
        player.delegate = self
        self.player = player
        player.play()
    }

    private func fetchAudio(for text: String, accessToken: String) async throws -> Data {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("speak"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return data
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in self?.player = nil }
    }
}
