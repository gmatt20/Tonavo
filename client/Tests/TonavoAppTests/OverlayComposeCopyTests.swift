import Testing
@testable import TonavoApp

struct OverlayComposeCopyTests {
    @Test func aFreshStartInvitesARequestAndNamesTheShortcut() {
        let copy = overlayComposeCopy(hasContext: false, shortcutTitle: "Right Control")
        #expect(copy.title == "What can I do for you?")
        #expect(copy.subtitle.contains("Right Control"))
    }

    @Test func aHeldConversationReadsAsPausedAndSaysHowToCarryOnOrEnd() {
        let copy = overlayComposeCopy(hasContext: true, shortcutTitle: "Right Control")
        #expect(copy.title == "Paused")
        #expect(copy.subtitle.contains("Right Control"))
        #expect(copy.subtitle.contains("Esc"))
    }
}
