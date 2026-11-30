import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct OAuthBrowserTests {
    private let callbackURL = URL(string: "tonavo://auth-callback?code=test")!
    private let authURL = URL(string: "https://accounts.google.com/o/oauth2/auth")!

    @Test func callbackFromTheBrowserCompletesTheWaitingSignIn() async throws {
        var browser: OAuthBrowser!
        browser = OAuthBrowser(openURL: { [callbackURL] _ in
            Task { @MainActor in browser.handleCallback(callbackURL) }
            return true
        })
        let result = try await browser.authenticate(url: authURL, callbackScheme: "tonavo")
        #expect(result == callbackURL)
    }

    @Test func callbackWithNoSignInWaitingIsIgnored() {
        let browser = OAuthBrowser(openURL: { _ in true })
        #expect(browser.handleCallback(callbackURL) == false)
    }

    @Test func browserThatFailsToOpenThrowsARecoverableError() async {
        let browser = OAuthBrowser(openURL: { _ in false })
        do {
            _ = try await browser.authenticate(url: authURL, callbackScheme: "tonavo")
            Issue.record("Expected failedToStart")
        } catch {
            #expect(error as? OAuthBrowserError == .failedToStart)
        }
    }
}
