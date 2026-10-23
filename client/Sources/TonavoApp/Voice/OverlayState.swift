import Foundation

enum OverlayState: Equatable {
    case idle
    case connecting
    case listening
    case working
    case result(summary: String, undoable: Bool)
    case error(String)
}
