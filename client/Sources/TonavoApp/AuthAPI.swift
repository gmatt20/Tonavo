import Foundation

enum AuthAPIError: Error {
    case requestFailed(status: Int)
}

enum AuthAPI {
    /// Hands the server the Google refresh token obtained from sign-in, once,
    /// so it can act on the user's Calendar later without them being signed
    /// in. See server/app/routes/auth.py's POST /auth/google-token.
    static func storeGoogleRefreshToken(_ refreshToken: String, accessToken: String) async throws {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("auth/google-token"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw AuthAPIError.requestFailed(status: status)
        }
    }
}
