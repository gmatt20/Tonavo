import Foundation

/// Ephemeral memory whose lifetime is the open widget, spanning voice sockets.
/// The generation prevents a late confirmation/undo from repopulating a dismissed
/// conversation. These limits match app/intent/conversation.py on the server.
struct WidgetConversation {
    private(set) var id = UUID()
    private(set) var turns: [ConversationTurn] = []
    private(set) var isActive = false
    static let maximumTurns = 6
    static let maximumBytes = 24_000

    mutating func activate() {
        isActive = true
    }

    mutating func append(_ turn: ConversationTurn, conversationID: UUID) {
        guard isActive, conversationID == id,
              turn.transcript.utf8.count <= 4000, turn.reply.utf8.count <= 4000,
              turn.outcomes.count <= 20 else { return }
        turns.append(turn)
        while turns.count > Self.maximumTurns { turns.removeFirst() }
        // Drop whole turns rather than truncating a request's meaning.
        while !turns.isEmpty {
            guard let data = try? JSONEncoder().encode(turns) else {
                turns.removeAll()
                break
            }
            if data.count <= Self.maximumBytes { break }
            turns.removeFirst()
        }
    }

    mutating func reset() {
        id = UUID()
        turns.removeAll()
        isActive = false
    }
}
