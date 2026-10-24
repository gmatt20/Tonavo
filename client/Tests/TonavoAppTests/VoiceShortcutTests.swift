import AppKit
import Testing
@testable import TonavoApp

@MainActor
struct VoiceShortcutTests {
    @Test func rightModifierReleaseDoesNotCountWhenLeftModifierIsHeld() {
        #expect(VoiceShortcut.rightOption.isPress(keyCode: 61, flags: NSEvent.ModifierFlags.option.rawValue | 0x40))
        #expect(!VoiceShortcut.rightOption.isPress(keyCode: 61, flags: NSEvent.ModifierFlags.option.rawValue | 0x20))
        #expect(!VoiceShortcut.rightOption.isPress(keyCode: 58, flags: NSEvent.ModifierFlags.option.rawValue | 0x40))
        #expect(VoiceShortcut.rightControl.isPress(keyCode: 62, flags: NSEvent.ModifierFlags.control.rawValue | 0x2000))
        #expect(!VoiceShortcut.rightControl.isPress(keyCode: 62, flags: NSEvent.ModifierFlags.control.rawValue | 0x1))
    }

    @Test func customShortcutPersistsAndFailedRegistrationKeepsPreviousBinding() throws {
        let suite = "com.tonavo.tests.shortcut.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let state = AppState(defaults: defaults)
        let custom = VoiceShortcut.combination(ShortcutCombination(keyCode: 40, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue, keyLabel: "K"))
        try state.setShortcut(custom)
        #expect(AppState(defaults: defaults).voiceShortcut == custom)
        state.onShortcutChangeRequested = { _ in throw ShortcutError.unavailable }
        #expect(throws: ShortcutError.self) { try state.setShortcut(.rightControl) }
        #expect(state.voiceShortcut == custom)
        #expect(AppState(defaults: defaults).voiceShortcut == custom)
        #expect(state.shortcutError != nil)
        try state.setShortcut(custom)
        #expect(state.shortcutError == nil)
    }

    @Test func invalidSavedShortcutFallsBackToDefault() {
        #expect(VoiceShortcut.restore("invalid") == .rightOption)
        #expect(VoiceShortcut.restore("rightControl") == .rightControl)
    }

    @Test func normalTypingAndCommonAppCommandsAreNotSupportedBindings() {
        #expect(!ShortcutCombination(keyCode: 0, modifiers: 0, keyLabel: "A").isSupported)
        #expect(!ShortcutCombination(keyCode: 0, modifiers: NSEvent.ModifierFlags.shift.rawValue, keyLabel: "A").isSupported)
        #expect(!ShortcutCombination(keyCode: 12, modifiers: NSEvent.ModifierFlags.command.rawValue, keyLabel: "Q").isSupported)
        #expect(ShortcutCombination(keyCode: 40, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue, keyLabel: "K").isSupported)
    }
}
