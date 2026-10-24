import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct CalendarConnectionModelTests {
    @Test func existingSessionWithoutCalendarAccessDoesNotCountAsConnected() async {
        let model = CalendarConnectionModel(checkAccess: { throw ServerAPIError.requestFailed(status: 409) }, connect: {})
        await model.refresh()
        #expect(model.state == .failed)
        #expect(!model.state.isBusy)
    }

    @Test func successfulOAuthStillRequiresSuccessfulCalendarRead() async {
        var signedIn = false
        let model = CalendarConnectionModel(
            checkAccess: {
                #expect(signedIn)
                throw ServerAPIError.requestFailed(status: 502)
            },
            connect: { signedIn = true }
        )
        await model.signIn()
        #expect(signedIn)
        #expect(model.state == .failed)
    }

    @Test func successfulReadAndRetryEnableContinuation() async {
        var hasAccess = false
        let model = CalendarConnectionModel(checkAccess: { hasAccess }, connect: { hasAccess = true })
        await model.refresh()
        #expect(model.state == .signedOut)
        await model.signIn()
        #expect(model.state == .connected)
    }

    @Test func oauthFailureDoesNotRunCalendarRead() async {
        var read = false
        let model = CalendarConnectionModel(checkAccess: { read = true; return true }, connect: { throw CancellationError() })
        await model.signIn()
        #expect(!read)
        #expect(model.state == .failed)
    }

    @Test func accountResetDiscardsAnInFlightConnectionResult() async {
        var model: CalendarConnectionModel!
        model = CalendarConnectionModel(checkAccess: {
            model.reset() // represents sign-out while a calendar read is pending
            return true
        }, connect: {})
        await model.refresh()
        #expect(model.state == .idle)
    }
}
