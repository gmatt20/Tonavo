import Foundation

enum CalendarConnectionState: Equatable {
    case idle
    case checking
    case connecting
    case signedOut
    case connected
    case failed

    var isBusy: Bool { self == .checking || self == .connecting }
}
