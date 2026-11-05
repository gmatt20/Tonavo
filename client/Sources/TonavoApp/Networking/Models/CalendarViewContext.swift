import Foundation

/// What's currently displayed on the Dashboard, sent with every voice
/// handshake so the agent can resolve "that meeting," "Wednesday," or
/// "Thursday afternoon" against what's actually on screen — see
/// server/app/intent/calendar_view.py. Reference context only, same trust
/// level as conversation history: never proof an event exists.
struct CalendarViewContext: Encodable {
    let mode: CalendarViewMode
    let windowStart: Date
    let windowEnd: Date

    enum CodingKeys: String, CodingKey {
        case mode
        case windowStart = "window_start"
        case windowEnd = "window_end"
    }
}
