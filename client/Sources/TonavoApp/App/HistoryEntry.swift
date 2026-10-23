import Foundation

struct HistoryEntry: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let transcript: String
    let summary: String
    let isError: Bool
}
