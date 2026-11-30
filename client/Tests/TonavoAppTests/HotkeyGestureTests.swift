import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct HotkeyGestureTests {
    private final class Clock {
        var current = Date(timeIntervalSinceReferenceDate: 0)
        func advance(_ seconds: TimeInterval) { current.addTimeInterval(seconds) }
    }

    @MainActor
    private struct Harness {
        let manager = HotkeyManager()
        let clock = Clock()
        var events: [String] { log.events }
        private let log = Log()
        final class Log { var events: [String] = [] }

        init() {
            let log = log, clock = clock
            manager.now = { clock.current }
            manager.onRecordingStart = { log.events.append("start") }
            manager.onRecordingStop = { log.events.append("stop") }
            manager.onCancelAndRestart = { log.events.append("interrupt") }
        }

        func press() { manager.handlePress(singlePress: false) }
    }

    @Test func doublePressOpensAndASinglePressSends() {
        let h = Harness()
        h.press(); h.clock.advance(0.2); h.press()
        h.clock.advance(3); h.press()
        #expect(h.events == ["start", "stop"])
    }

    @Test func aSinglePressWhileThinkingInterruptsAtOnceWithoutWaiting() {
        let h = Harness()
        h.manager.shouldCancelAndRestart = { true }
        h.press()
        #expect(h.events == ["interrupt"])
    }

    @Test func aLaterPressAfterInterruptingStopsAndSends() {
        let h = Harness()
        h.manager.shouldCancelAndRestart = { true }
        h.press(); h.clock.advance(4); h.press()
        #expect(h.events == ["interrupt", "stop"])
    }

    @Test func aSinglePressOnAShownResultSpeaksAgainAtOnce() {
        let h = Harness()
        h.manager.isShowingResult = { true }
        h.press()
        #expect(h.events == ["start"])
    }

    @Test func aSecondQuickPressAfterInterruptingStillStopsAndSendsNeverCloses() {
        let h = Harness()
        h.manager.shouldCancelAndRestart = { true }
        h.press(); h.clock.advance(0.4); h.press()
        #expect(h.events == ["interrupt", "stop"])
    }
}
