import Foundation

/// A Google permission Tonavo needs, in the user's terms: what it is called
/// on Google's consent screen and what Tonavo does with it. The raw values
/// are the keys the server reports from `GET /auth/permissions`.
enum GooglePermission: String, CaseIterable, Identifiable {
    case calendarEvents = "calendar_events"
    case calendarList = "calendar_list"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calendarEvents: "See and edit your calendar events"
        case .calendarList: "See which calendars you have"
        }
    }

    /// What Tonavo uses it for.
    var purpose: String {
        switch self {
        case .calendarEvents: "Lets Tonavo read your schedule, and create, move or delete events when you ask."
        case .calendarList: "Lets Tonavo include every calendar you can see, work and personal, when it looks for free time."
        }
    }

    /// What stops working without it, finishing "Tonavo can't …".
    var limitation: String {
        switch self {
        case .calendarEvents: "read or change your events"
        case .calendarList: "see all of your calendars"
        }
    }
}

/// The server's answer to `GET /auth/permissions`.
struct GooglePermissionsDTO: Decodable {
    let connected: Bool
    let granted: [String]
    let missing: [String]
}

/// What the app keeps of it: whether Google still honors Tonavo's access, and
/// which required permissions are switched off.
struct GooglePermissionsStatus: Equatable {
    let connected: Bool
    let missing: [GooglePermission]

    init(connected: Bool, missing: [GooglePermission]) {
        self.connected = connected
        self.missing = missing
    }

    init(_ dto: GooglePermissionsDTO) {
        self.init(connected: dto.connected, missing: dto.missing.compactMap(GooglePermission.init(rawValue:)))
    }

    var needsAttention: Bool { !connected || !missing.isEmpty }

    /// One sentence for a banner or notice, or nil when nothing is wrong.
    var summary: String? {
        if !connected { return "Google access was removed, so Tonavo can't reach your calendar." }
        guard !missing.isEmpty else { return nil }
        return "Tonavo can't \(missing.map(\.limitation).formatted(.list(type: .and))) because that permission is turned off."
    }
}
