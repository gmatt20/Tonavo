import Foundation

/// A single real event from the user's calendar, kept close to Google's own
/// shape rather than normalized — the server passes these through untouched.
/// `location`/`description`/`attendees`/`hangoutLink`/`conferenceData`/
/// `htmlLink` were already arriving in every fetch (Google's own event
/// resource); they just weren't decoded until the detail popover and Join
/// button needed them — no server change required.
struct CalendarEventDTO: Decodable, Identifiable {
    let id: String
    let summary: String?
    let start: CalendarEventTimeDTO
    let end: CalendarEventTimeDTO
    let location: String?
    let description: String?
    let attendees: [CalendarEventAttendeeDTO]?
    let hangoutLink: String?
    let conferenceData: CalendarConferenceDataDTO?
    /// Google's own link to this exact event in the real Calendar web UI —
    /// the deliberate release valve for anything Tonavo doesn't try to
    /// rebuild (recurring-series edits, attachments, guest permissions).
    let htmlLink: String?

    // Explicit defaults below exist only so the memberwise initializer
    // (used by #Preview and tests) can still omit these — decoding missing
    // JSON keys as nil already works without them, since every property
    // here is Optional.
    init(
        id: String, summary: String?, start: CalendarEventTimeDTO, end: CalendarEventTimeDTO,
        location: String? = nil, description: String? = nil, attendees: [CalendarEventAttendeeDTO]? = nil,
        hangoutLink: String? = nil, conferenceData: CalendarConferenceDataDTO? = nil, htmlLink: String? = nil
    ) {
        self.id = id
        self.summary = summary
        self.start = start
        self.end = end
        self.location = location
        self.description = description
        self.attendees = attendees
        self.hangoutLink = hangoutLink
        self.conferenceData = conferenceData
        self.htmlLink = htmlLink
    }

    /// The best single join link for this event — prefers conferenceData's
    /// video entry point (covers Zoom/Teams added via "Add conferencing")
    /// over the plain Meet shortcut, since it's the more general source.
    var joinLink: URL? {
        if let uri = conferenceData?.entryPoints?.first(where: { $0.entryPointType == "video" })?.uri {
            return URL(string: uri)
        }
        if let hangoutLink { return URL(string: hangoutLink) }
        return nil
    }
}

struct CalendarEventAttendeeDTO: Decodable {
    let email: String
    let displayName: String?
    let responseStatus: String?
    let organizer: Bool?

    var name: String { displayName ?? email }
    /// For a compact initial-letter avatar — the attendee resource never
    /// includes a photo, so this is as rich as it gets without a separate,
    /// unnecessary People API call.
    var initial: String { String((displayName ?? email).first ?? "?").uppercased() }
}

struct CalendarConferenceDataDTO: Decodable {
    let entryPoints: [CalendarConferenceEntryPointDTO]?
}

struct CalendarConferenceEntryPointDTO: Decodable {
    let entryPointType: String
    let uri: String
}

struct CalendarEventTimeDTO: Decodable {
    /// Set for a timed event; `date` is set instead for an all-day one.
    let dateTime: String?
    let date: String?

    var isAllDay: Bool { date != nil }

    /// The best `Date` parsed from whichever field is actually set.
    var resolvedDate: Date? {
        if let dateTime {
            return ISO8601DateFormatter().date(from: dateTime)
        }
        if let date {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            formatter.timeZone = TimeZone(identifier: "UTC")
            return formatter.date(from: date)
        }
        return nil
    }
}
