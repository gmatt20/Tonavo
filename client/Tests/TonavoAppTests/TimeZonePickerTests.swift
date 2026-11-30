import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct TimeZonePickerTests {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    @Test func noOverrideMeansFollowingTheMac() {
        #expect(TimeZonePicker.summary(override: nil, system: paris) == "Following this Mac (Europe/Paris).")
    }

    @Test func anOverrideIsNamedInstead() {
        #expect(TimeZonePicker.summary(override: "Asia/Tokyo", system: paris) == "Using Asia/Tokyo.")
    }
}
