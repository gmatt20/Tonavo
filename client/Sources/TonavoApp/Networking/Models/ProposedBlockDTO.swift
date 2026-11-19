import Foundation

/// One concrete block the server's planner proposed for the week — drawn as a
/// dashed "ghost" block on the timeline until the user accepts the whole plan
/// as one unit. See server/app/calendar/planner.py.
struct ProposedBlockDTO: Decodable, Identifiable, Equatable {
    let title: String
    let start: Date
    let end: Date
    var id: String { "\(title)-\(start.timeIntervalSince1970)" }
}
