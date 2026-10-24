import Foundation

enum CalendarAPI {
    /// Fetches the real events in [start, end) for the Dashboard's calendar
    /// preview — see server/app/routes/calendar.py's GET /calendar/preview.
    static func preview(start: Date, end: Date, accessToken: String) async throws -> [CalendarEventDTO] {
        guard var components = URLComponents(
            url: ServerConfig.httpBaseURL.appendingPathComponent("calendar/preview"),
            resolvingAgainstBaseURL: false
        ) else {
            throw ServerAPIError.requestFailed(status: -1)
        }
        let formatter = ISO8601DateFormatter()
        components.queryItems = [
            URLQueryItem(name: "start", value: formatter.string(from: start)),
            URLQueryItem(name: "end", value: formatter.string(from: end)),
        ]
        guard let url = components.url else {
            throw ServerAPIError.requestFailed(status: -1)
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServerAPIError.requestFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONDecoder().decode(PreviewResponse.self, from: data).events
    }

    private struct PreviewResponse: Decodable {
        let events: [CalendarEventDTO]
    }
}
