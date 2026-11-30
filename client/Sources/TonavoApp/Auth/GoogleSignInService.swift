import Auth
import AppKit
import Foundation

/// Signs the user in with Google through Supabase, requesting Calendar
/// access and offline (refresh-token) consent in the same flow. The session
/// is persisted in the Keychain by the SDK, so sign-in only happens once.
@MainActor
final class GoogleSignInService {
    private let auth: AuthClient
    private let browser = OAuthBrowser()

    init() {
        auth = AuthClient(
            configuration: AuthClient.Configuration(
                url: SupabaseConfig.projectURL.appendingPathComponent("auth/v1"),
                headers: ["apikey": SupabaseConfig.anonKey],
                flowType: .pkce,
                localStorage: KeychainLocalStorage()
            )
        )
    }

    /// The signed-in user's current Supabase access token, refreshing it
    /// first if it's expired. Throws if nobody is signed in yet.
    func currentAccessToken() async throws -> String {
        try await auth.session.accessToken
    }

    /// Nil if nobody is signed in yet; never throws.
    func currentAccessTokenIfSignedIn() async -> String? {
        try? await currentAccessToken()
    }

    /// The SDK removes the local Keychain session before contacting its
    /// logout endpoint. A network failure must not prevent local sign-out.
    func signOut() async {
        try? await auth.signOut(scope: .local)
    }

    /// Completes a sign-in when the browser redirects back to `tonavo://`.
    @discardableResult
    func handleCallback(_ url: URL) -> Bool {
        browser.handleCallback(url)
    }

    /// Opens Google sign-in in the default browser. Returns the Supabase
    /// access token (for our server's websocket) and Google's refresh token
    /// (to hand to POST /auth/google-token so the server can act on the
    /// Calendar later).
    func signIn() async throws -> (accessToken: String, googleRefreshToken: String?) {
        let browser = browser
        let session = try await auth.signInWithOAuth(
            provider: .google,
            redirectTo: URL(string: "tonavo://auth-callback"),
            // calendar.events covers reading/writing events; calendarlist.readonly
            // is what list_events needs to enumerate every calendar through
            // calendarList.list(). Without the second scope, /calendar/preview
            // fails with "insufficient authentication scopes" and onboarding
            // never completes.
            scopes: "https://www.googleapis.com/auth/calendar.events "
                + "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
            queryParams: [("access_type", "offline"), ("prompt", "consent")],
            launchFlow: { url in
                try await browser.authenticate(url: url, callbackScheme: "tonavo")
            }
        )
        return (session.accessToken, session.providerRefreshToken)
    }
}
