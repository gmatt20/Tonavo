import Foundation

/// One push-to-talk session over the server's /ws/voice endpoint: sends the
/// calendar-context handshake, streams mic audio, and surfaces transcript and
/// action events back to whoever is driving the session (the overlay).
final class VoiceSessionClient: NSObject, @unchecked Sendable {
    var onTranscript: ((String, Bool) -> Void)?
    var onActions: ((ActionsMessage) -> Void)?
    var onError: ((String) -> Void)?

    private var task: URLSessionWebSocketTask?
    private let session: URLSession
    private let serverURL: URL

    init(serverURL: URL = URL(string: "ws://localhost:8000/ws/voice")!) {
        self.serverURL = serverURL
        self.session = URLSession(configuration: .default)
        super.init()
    }

    func start(calendarContext: [String: Any]) {
        let task = session.webSocketTask(with: serverURL)
        self.task = task
        task.resume()
        sendJSON(calendarContext)
        receiveLoop()
    }

    func sendAudioChunk(_ data: Data) {
        task?.send(.data(data)) { [weak self] error in
            if let error { self?.onError?("Send failed: \(error.localizedDescription)") }
        }
    }

    func end() {
        task?.send(.string("__end__")) { [weak self] error in
            if let error { self?.onError?("End failed: \(error.localizedDescription)") }
        }
    }

    private func sendJSON(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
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
                return
            case .success(let message):
                self.handle(message)
                self.receiveLoop()
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        guard case .string(let text) = message, let data = text.data(using: .utf8) else { return }
        guard let type = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let kind = type["type"] as? String else { return }

        let decoder = JSONDecoder()
        switch kind {
        case "transcript":
            if let msg = try? decoder.decode(TranscriptMessage.self, from: data) {
                onTranscript?(msg.text, msg.isFinal)
            }
        case "actions":
            if let msg = try? decoder.decode(ActionsMessage.self, from: data) {
                onActions?(msg)
            }
        case "error":
            if let msg = try? decoder.decode(ErrorMessage.self, from: data) {
                onError?(msg.message)
            }
        default:
            break
        }
    }
}
