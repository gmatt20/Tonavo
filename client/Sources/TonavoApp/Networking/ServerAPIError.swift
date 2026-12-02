import Foundation

/// Shared by every REST call to our server (AuthAPI, SpeechOutputService).
enum ServerAPIError: Error {
    case requestFailed(status: Int)
    /// The server said no and said why in words meant for the user — a usage
    /// limit, with when it lifts. Shown as it is.
    case refused(message: String)

    /// The error for a failed response: the server's own explanation when it
    /// refused with one (HTTP 429's `detail`), otherwise just the status.
    static func failure(status: Int, body: Data) -> ServerAPIError {
        struct Detail: Decodable { let detail: String }
        if status == 429, let detail = try? JSONDecoder().decode(Detail.self, from: body) {
            return .refused(message: detail.detail)
        }
        return .requestFailed(status: status)
    }
}
