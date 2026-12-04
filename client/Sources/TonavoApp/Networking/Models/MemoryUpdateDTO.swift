import Foundation

/// What the agent was told to remember about the user, or to drop. The app
/// keeps these facts itself and sends them with every request.
struct MemoryUpdateDTO: Decodable, Equatable {
    let remember: [String]
    let forget: [String]
}
