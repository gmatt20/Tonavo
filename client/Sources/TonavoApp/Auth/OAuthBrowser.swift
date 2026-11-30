import AppKit

/// Runs OAuth in the user's default browser, where their Google session and
/// password manager already live, instead of an in-app sheet. The browser
/// returns through the `tonavo://` URL scheme; `AppDelegate` hands that URL
/// to `handleCallback(_:)`. Supabase still creates the authorization URL and
/// exchanges the PKCE code.
@MainActor
final class OAuthBrowser {
    private let openURL: @MainActor (URL) -> Bool
    private var pending: OAuthCallback?

    init(openURL: @escaping @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.openURL = openURL
    }

    /// Opens `url` in the browser and suspends until the callback arrives.
    /// A newer attempt supersedes an abandoned one (a closed browser tab
    /// never reports back), so a retry is never blocked.
    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        pending?.completion(nil, CancellationError())
        defer { pending = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let callback = OAuthCallback(continuation)
            pending = callback
            if !openURL(url) {
                callback.completion(nil, OAuthBrowserError.failedToStart)
            }
        }
    }

    /// Returns whether `url` completed a sign-in that was waiting for it.
    @discardableResult
    func handleCallback(_ url: URL) -> Bool {
        guard let pending else { return false }
        pending.completion(url, nil)
        self.pending = nil
        return true
    }
}
