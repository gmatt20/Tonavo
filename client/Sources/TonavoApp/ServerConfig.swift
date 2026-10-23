import Foundation

enum ServerConfig {
    static let httpBaseURL = URL(string: "http://localhost:8000")!
    static let voiceWebSocketURL = URL(string: "ws://localhost:8000/ws/voice")!
}
