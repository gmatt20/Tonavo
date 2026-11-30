import Foundation

enum PermissionsAPI {
    /// Which Google permissions the user actually granted — see the server's
    /// `GET /auth/permissions`. Google's consent screen lets people untick
    /// individual permissions, so signing in doesn't guarantee all of them.
    static func fetch(accessToken: String) async throws -> GooglePermissionsDTO {
        var request = URLRequest(url: ServerConfig.httpBaseURL.appendingPathComponent("auth/permissions"))
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONDecoder().decode(GooglePermissionsDTO.self, from: data)
    }
}
