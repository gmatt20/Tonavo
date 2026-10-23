import Foundation

/// Shared by every REST call to our server (AuthAPI, SpeechOutputService).
enum ServerAPIError: Error {
    case requestFailed(status: Int)
}
