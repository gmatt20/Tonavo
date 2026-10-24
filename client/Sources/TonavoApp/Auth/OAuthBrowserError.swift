import Foundation

enum OAuthBrowserError: LocalizedError {
    case missingWindow
    case alreadyRunning
    case failedToStart
    case missingCallback

    var errorDescription: String? {
        switch self {
        case .missingWindow: "Open Tonavo before connecting with Google."
        case .alreadyRunning: "A Google sign-in is already in progress."
        case .failedToStart: "Couldn’t open Google sign-in. Please try again."
        case .missingCallback: "Google sign-in didn’t return a result. Please try again."
        }
    }
}
