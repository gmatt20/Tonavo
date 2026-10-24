import Foundation

enum ShortcutError: LocalizedError {
    case unsupported
    case unavailable

    var errorDescription: String? {
        switch self {
        case .unsupported: "Use a combination with Command, Control, or Option. Common typing and app shortcuts are reserved."
        case .unavailable: "That shortcut is already in use or unavailable. Choose another combination."
        }
    }
}
