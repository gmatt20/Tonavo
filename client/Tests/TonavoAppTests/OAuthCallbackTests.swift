import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct OAuthCallbackTests {
    @Test func backgroundCompletionReturnsToMainActor() async throws {
        let expected = try #require(URL(string: "tonavo://auth-callback?code=test"))
        let result: URL = try await withCheckedThrowingContinuation { continuation in
            let completion = OAuthCallback(continuation).completion
            Task.detached {
                completion(expected, nil)
            }
        }
        MainActor.assertIsolated()
        #expect(result == expected)
    }

    @Test func backgroundCancellationPropagatesWithoutQueueAssertions() async {
        do {
            let _: URL = try await withCheckedThrowingContinuation { continuation in
                let completion = OAuthCallback(continuation).completion
                Task.detached { completion(nil, CancellationError()) }
            }
            Issue.record("Expected cancellation")
        } catch {
            #expect(error is CancellationError)
        }
    }

    @Test func missingCallbackBecomesRecoverableError() async {
        do {
            let _: URL = try await withCheckedThrowingContinuation { continuation in
                OAuthCallback(continuation).completion(nil, nil)
            }
            Issue.record("Expected a callback error")
        } catch {
            #expect(error is OAuthBrowserError)
        }
    }

    @Test func duplicateCompletionOnlyResumesOnce() async throws {
        let expected = try #require(URL(string: "tonavo://auth-callback?code=test"))
        let result: URL = try await withCheckedThrowingContinuation { continuation in
            let completion = OAuthCallback(continuation).completion
            Task.detached {
                completion(expected, nil)
                completion(nil, OAuthBrowserError.failedToStart)
            }
        }
        #expect(result == expected)
    }
}
