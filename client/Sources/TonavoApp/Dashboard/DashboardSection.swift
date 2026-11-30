import Foundation

/// Which inline destination the main content area shows.
enum DashboardSection: CaseIterable {
    case home, journal, settings

    var label: String {
        switch self {
        case .home: "Home"
        case .journal: "Journal"
        case .settings: "Settings"
        }
    }

    var symbolName: String {
        switch self {
        case .home: "house"
        case .journal: "book.closed"
        case .settings: "gearshape"
        }
    }
}
