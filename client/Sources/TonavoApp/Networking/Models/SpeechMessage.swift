import Foundation

/// The reply's synthesized audio, sent over /ws/voice right after "actions"
/// when the client asked for speech in its handshake — see app/main.py.
struct SpeechMessage: Decodable {
    let audioBase64: String

    enum CodingKeys: String, CodingKey {
        case audioBase64 = "audio_base64"
    }
}
