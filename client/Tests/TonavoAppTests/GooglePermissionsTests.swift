import Foundation
import Testing
@testable import TonavoApp

struct GooglePermissionsTests {
    @Test func theServersAnswerBecomesTheStatusAndUnknownKeysAreIgnored() throws {
        let json = #"{"connected":true,"granted":["calendar_events"],"missing":["calendar_list","something_new"]}"#
        let dto = try JSONDecoder().decode(GooglePermissionsDTO.self, from: Data(json.utf8))
        let status = GooglePermissionsStatus(dto)
        #expect(status.connected)
        #expect(status.missing == [.calendarList])
        #expect(status.needsAttention)
    }

    @Test func fullAccessNeedsNoAttentionAndHasNoSummary() {
        let status = GooglePermissionsStatus(connected: true, missing: [])
        #expect(!status.needsAttention)
        #expect(status.summary == nil)
    }

    @Test func aMissingPermissionIsNamedByWhatTonavoCantDo() {
        let summary = GooglePermissionsStatus(connected: true, missing: [.calendarEvents]).summary
        #expect(summary?.contains("read or change your events") == true)
    }

    @Test func severalMissingPermissionsReadAsOneSentence() {
        let summary = GooglePermissionsStatus(connected: true, missing: [.calendarEvents, .calendarList]).summary
        #expect(summary?.contains("read or change your events") == true)
        #expect(summary?.contains("see all of your calendars") == true)
    }

    @Test func revokedAccessIsItsOwnMessage() {
        let status = GooglePermissionsStatus(connected: false, missing: [])
        #expect(status.needsAttention)
        #expect(status.summary?.contains("removed") == true)
    }
}
