import AppKit
import AuthenticationServices

/// Owns the browser session and presents it from Tonavo's existing window.
/// Supabase still creates the authorization URL and exchanges the PKCE code.
@MainActor
final class OAuthBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let anchor: NSWindow
    private var session: ASWebAuthenticationSession?

    init(anchor: NSWindow) {
        self.anchor = anchor
        super.init()
    }

    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        guard session == nil else { throw OAuthBrowserError.alreadyRunning }
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let callback = OAuthCallback(continuation)
            let session = ASWebAuthenticationSession(
                url: url, callback: .customScheme(callbackScheme), completionHandler: callback.completion
            )
            session.presentationContextProvider = self
            self.session = session
            if !session.start() {
                callback.completion(nil, OAuthBrowserError.failedToStart)
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor
    }
}
