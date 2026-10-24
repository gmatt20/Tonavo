import AppKit

enum VoiceShortcut: Codable, Equatable {
    case rightOption
    case rightControl
    case combination(ShortcutCombination)

    var title: String {
        switch self {
        case .rightOption: "Right Option"
        case .rightControl: "Right Control"
        case .combination(let shortcut): shortcut.title
        }
    }

    var requiresDoublePress: Bool {
        switch self {
        case .combination: false
        default: true
        }
    }

    var startInstruction: String {
        "\(requiresDoublePress ? "Double-press" : "Press") \(title) to talk"
    }

    var storageValue: String {
        switch self {
        case .rightOption: "rightOption"
        case .rightControl: "rightControl"
        case .combination:
            String(data: (try? JSONEncoder().encode(self)) ?? Data(), encoding: .utf8) ?? "rightOption"
        }
    }

    static func restore(_ value: String?) -> VoiceShortcut {
        if value == "rightControl" { return .rightControl }
        guard let value, let shortcut = try? JSONDecoder().decode(Self.self, from: Data(value.utf8)),
              case .combination(let combination) = shortcut, combination.isSupported else { return .rightOption }
        return shortcut
    }

    func isPress(keyCode: UInt16, flags: UInt) -> Bool {
        // Right-hand device masks from IOKit IOLLEvent.h distinguish a right
        // key release while the corresponding left modifier is still held.
        switch self {
        case .rightOption: keyCode == 0x3D && flags & 0x40 != 0
        case .rightControl: keyCode == 0x3E && flags & 0x2000 != 0
        case .combination: false
        }
    }
}
