import AppKit
import Testing
@testable import TonavoApp

@MainActor
struct ShortcutRecordingTests {
    private func keyDown(_ keyCode: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: keyCode
        ))
    }

    @Test(arguments: [
        (UInt16(49), " ", NSEvent.ModifierFlags.option),
        (UInt16(49), " ", NSEvent.ModifierFlags([.command, .shift])),
        (UInt16(40), "k", NSEvent.ModifierFlags([.control, .option])),
    ])
    func commonCombinationsAreAcceptedFromTheKeyDownAlone(keyCode: UInt16, characters: String, flags: NSEvent.ModifierFlags) throws {
        let combination = try ShortcutCombination(event: keyDown(keyCode, characters, flags))
        #expect(combination.isSupported)
    }

    @Test func reservedAndModifierlessKeysAreRejected() throws {
        #expect(throws: ShortcutError.self) { try ShortcutCombination(event: keyDown(8, "c", .command)) }
        #expect(throws: ShortcutError.self) { try ShortcutCombination(event: keyDown(96, "", [])) }
    }
}
