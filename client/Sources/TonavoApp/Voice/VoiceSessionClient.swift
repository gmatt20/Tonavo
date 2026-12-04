import Foundation

/// One push-to-talk session over the server's /ws/voice endpoint. Waits for
/// the socket to actually open (`onConnected`) before the caller should start
/// capturing audio — a dead server must never result in a silently-listening
/// mic. Once open it sends the Supabase access-token handshake (the server
/// resolves the real calendar context itself), streams mic audio, and
/// surfaces transcript and action events back to the overlay.
///
/// `@unchecked Sendable` only holds up because the URLSession below is
/// built with `delegateQueue: .main`: every delegate callback and every
/// `receive`/`send` completion handler is then guaranteed to land on the
/// main thread, same as `start`/`cancel`/`end`/`sendAudioChunk` are always
/// called from. Without that, this type's mutable state (`task`,
/// `isConnected`, `pendingAccessToken`) is touched from two threads with no
/// synchronization — a real crash this session once hit, surfaced by
/// cancelling one session right as a new one spins up, fast enough (on
/// localhost) to overlap with the old one's in-flight teardown callback.
final class VoiceSessionClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    var onConnected: (() -> Void)?
    var onTranscript: ((String, Bool) -> Void)?
    var onStatus: ((String) -> Void)?
    var onActions: ((ActionsMessage) -> Void)?
    var onSpeech: ((Data) -> Void)?
    var onError: ((String) -> Void)?

    private var task: URLSessionWebSocketTask?
    private var urlSession: URLSession!
    private let serverURL: URL
    private var handshake: VoiceSessionHandshake?
    /// Whether the server will follow "actions" with a "speech" message —
    /// set from the same handshake flag, so the receive loop knows "actions"
    /// isn't the last message to expect in that case.
    private var expectsSpeech = false
    private var isConnected = false

    init(serverURL: URL = ServerConfig.voiceWebSocketURL) {
        self.serverURL = serverURL
        super.init()
        urlSession = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
    }

    func start(
        accessToken: String, speakRepliesEnabled: Bool, timeZoneIdentifier: String,
        conversation: [ConversationTurn] = [], calendarView: CalendarViewContext? = nil, profile: [String] = []
    ) {
        handshake = VoiceSessionHandshake(
            accessToken: accessToken, speakReplies: speakRepliesEnabled,
            timezone: timeZoneIdentifier, conversation: conversation, calendarView: calendarView, profile: profile
        )
        expectsSpeech = speakRepliesEnabled
        let task = urlSession.webSocketTask(with: serverURL)
        self.task = task
        task.resume()
    }

    /// Give up on a session that never connected (e.g. hotkey released before
    /// the server answered). Does nothing once a normal `end()` is in flight.
    func cancel() {
        task?.cancel(with: .normalClosure, reason: nil)
    }

    func sendAudioChunk(_ data: Data) {
        task?.send(.data(data)) { [weak self] error in
            if let error { self?.onError?("Send failed: \(error.localizedDescription)") }
        }
    }

    func end() {
        guard isConnected else {
            cancel()
            return
        }
        task?.send(.string("__end__")) { [weak self] error in
            if let error { self?.onError?("End failed: \(error.localizedDescription)") }
        }
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        isConnected = true
        guard let handshake else { return }
        sendJSON(handshake)
        self.handshake = nil
        receiveLoop()
        onConnected?()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, !isConnected else { return }
        onError?("Couldn't reach the Tonavo server: \(error.localizedDescription)")
    }

    private func sendJSON(_ object: some Encodable) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601 // only the handshake's calendarView uses Date; harmless elsewhere
        guard let data = try? encoder.encode(object),
              let text = String(data: data, encoding: .utf8) else { return }
        task?.send(.string(text)) { [weak self] error in
            if let error { self?.onError?("Handshake failed: \(error.localizedDescription)") }
        }
    }

    private func receiveLoop() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.onError?(error.localizedDescription)
            case .success(let message):
                // The server closes the socket right after the session's
                // last message ("error", "speech" when expected, or
                // "actions" otherwise) — looping again past that would just
                // race the close and report a bogus transport error over a
                // perfectly successful (or already-reported) completion.
                if !self.handle(message) {
                    self.receiveLoop()
                }
            }
        }
    }

    /// Returns true if this message ends the session — no more are expected.
    @discardableResult
    private func handle(_ message: URLSessionWebSocketTask.Message) -> Bool {
        guard case .string(let text) = message, let data = text.data(using: .utf8) else { return false }
        guard let type = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let kind = type["type"] as? String else { return false }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601 // only ActionsMessage.focusWindow uses this; harmless elsewhere
        switch kind {
        case "transcript":
            if let msg = try? decoder.decode(TranscriptMessage.self, from: data) {
                onTranscript?(msg.text, msg.isFinal)
            }
            return false
        case "status":
            if let msg = try? decoder.decode(StatusMessage.self, from: data) {
                onStatus?(msg.message)
            }
            return false
        case "actions":
            if let msg = try? decoder.decode(ActionsMessage.self, from: data) {
                onActions?(msg)
            }
            // When speech was requested, a "speech" message follows this
            // one before the server closes — only that one actually ends
            // the session in that case.
            return !expectsSpeech
        case "speech":
            if let msg = try? decoder.decode(SpeechMessage.self, from: data),
               let audio = Data(base64Encoded: msg.audioBase64) {
                onSpeech?(audio)
            }
            return true
        case "error":
            if let msg = try? decoder.decode(ErrorMessage.self, from: data) {
                onError?(msg.message)
            }
            return true
        default:
            return false
        }
    }
}
