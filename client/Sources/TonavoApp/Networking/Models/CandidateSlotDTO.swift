import Foundation

/// One real, open time slot computed from the actual calendar — see
/// server/app/calendar/free_time.py. Never a suggestion the model guessed
/// at; the Dashboard highlights these directly rather than the user having
/// to parse exact times out of the spoken reply.
struct CandidateSlotDTO: Decodable, Identifiable, Equatable {
    let start: Date
    let end: Date
    var id: Date { start }
}
