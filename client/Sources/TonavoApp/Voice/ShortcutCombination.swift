import AppKit
import Carbon.HIToolbox

struct ShortcutCombination: Codable, Equatable {
    let keyCode: UInt16
    let modifiers: UInt
    let keyLabel: String

    var isSupported: Bool {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        let meaningful: NSEvent.ModifierFlags = [.command, .control, .option]
        let allowed = meaningful.union(.shift)
        guard !flags.intersection(meaningful).isEmpty, flags.subtracting(allowed).isEmpty,
              !keyLabel.isEmpty, keyLabel.count <= 16,
              ![54, 55, 56, 57, 58, 59, 60, 61, 62, 63].contains(keyCode) else { return false }
        // Protect common app commands and Force Quit; other registered
        // conflicts are checked by exclusive system hotkey registration.
        if flags == .command, [0, 1, 3, 6, 7, 8, 9, 12, 13, 45, 46, 35, 43].contains(keyCode) { return false }
        if keyCode == 53 { return false }
        return true
    }

    var title: String {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        return (flags.contains(.control) ? "⌃" : "")
            + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "")
            + (flags.contains(.command) ? "⌘" : "") + keyLabel
    }

    var carbonModifiers: UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        return (flags.contains(.control) ? UInt32(controlKey) : 0)
            | (flags.contains(.option) ? UInt32(optionKey) : 0)
            | (flags.contains(.shift) ? UInt32(shiftKey) : 0)
            | (flags.contains(.command) ? UInt32(cmdKey) : 0)
    }

    init(event: NSEvent) throws {
        keyCode = event.keyCode
        modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift]).rawValue
        let names: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
        ]
        keyLabel = names[event.keyCode] ?? (event.charactersIgnoringModifiers ?? "").uppercased()
        guard isSupported else { throw ShortcutError.unsupported }
    }

    init(keyCode: UInt16, modifiers: UInt, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }
}
