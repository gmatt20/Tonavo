import Foundation

enum OverlayState: Equatable {
    case idle
    /// Open for a typed request, before anything has been asked.
    case compose
    case connecting
    case listening
    case working
    case result(summary: String, undoable: Bool)
    case error(String)
}
