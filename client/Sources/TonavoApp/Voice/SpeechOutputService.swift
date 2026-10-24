import AVFoundation

/// Speaks short confirmation/result text aloud via the server's Deepgram
/// Flux TTS (POST /speak), played locally with AVAudioPlayer. Failures here
/// are non-critical — the visual confirmation has already been shown — so
/// they're swallowed rather than surfaced as a session error.
@MainActor
final class SpeechOutputService: NSObject, AVAudioPlayerDelegate {
    /// Per-bar playback level, roughly 0...1 each — a short rolling window
    /// of real metered samples (not one shared level), so the overlay's
    /// waveform can react to Tonavo's own voice the same way it reacts to
    /// the microphone.
    var onLevels: (([Float]) -> Void)?
    /// True for as long as a reply is actually audible.
    var onSpeakingChanged: ((Bool) -> Void)?

    private var player: AVAudioPlayer?
    private var playbackGeneration = UUID()
    private var meteringTask: Task<Void, Never>?

    /// Fetches audio for `text` from POST /speak, then plays it. Used for
    /// speech the server didn't already synthesize for this exchange — e.g.
    /// a client-side error, or a confirmation result from /actions/confirm.
    func speak(_ text: String, accessToken: String) async {
        guard !text.isEmpty else { return }
        let generation = playbackGeneration
        guard let audio = try? await fetchAudio(for: text, accessToken: accessToken) else { return }
        guard generation == playbackGeneration else { return }
        play(audio)
    }

    /// Plays audio the server already synthesized and sent alongside the
    /// reply — the common case, skipping the separate fetch entirely.
    func play(_ audio: Data) {
        guard let newPlayer = try? AVAudioPlayer(data: audio) else { return }

        meteringTask?.cancel()
        player?.stop()
        newPlayer.delegate = self
        newPlayer.isMeteringEnabled = true
        player = newPlayer
        newPlayer.play()
        startMetering(newPlayer)
    }

    /// Cuts a reply off mid-sentence (e.g. the user dismissed the overlay).
    /// The metering loop notices `isPlaying` go false on its next tick and
    /// resets levels/isSpeaking itself, so there's nothing else to clean up.
    func stop() {
        playbackGeneration = UUID()
        player?.stop()
    }

    /// Samples the player's real metering every ~50ms into a short rolling
    /// window — one slot per waveform bar — so the bars show a trailing
    /// slice of the actual reply audio rather than all mirroring one number.
    private func startMetering(_ player: AVAudioPlayer) {
        onSpeakingChanged?(true)
        var history = Array(repeating: Float(0), count: AudioCapture.levelBandCount)
        meteringTask = Task { [weak self] in
            while let self, player.isPlaying, !Task.isCancelled {
                player.updateMeters()
                let db = player.averagePower(forChannel: 0)
                let amplitude: Float = db <= -60 ? 0 : pow(10, db / 20) // -60dB floor reads as silence
                history.removeFirst()
                history.append(amplitude)
                self.onLevels?(history)
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            self?.onLevels?(Array(repeating: 0, count: AudioCapture.levelBandCount))
            self?.onSpeakingChanged?(false)
        }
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
        Task { @MainActor [weak self] in
            self?.player = nil
            self?.meteringTask?.cancel()
        }
    }
}
