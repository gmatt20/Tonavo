import Foundation

struct TranscriptMessage: Decodable {
    let type: String
    let text: String
    let isFinal: Bool

    enum CodingKeys: String, CodingKey {
        case type, text
        case isFinal = "is_final"
    }
}
