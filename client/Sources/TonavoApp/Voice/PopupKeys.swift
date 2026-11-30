import Foundation

/// The pop-up's own keyboard: Esc closes it and Tab switches to typing. The
/// pop-up never takes keyboard focus during a voice session, so these are
/// claimed system-wide, and only while they have a job — the moment the
/// pop-up closes (or no longer needs a key) the key goes back to the app
/// the user is in.
@MainActor
final class PopupKeys {
    private static let escapeKeyCode: UInt16 = 53
    private static let tabKeyCode: UInt16 = 48

    private var escape: RegisteredHotkey?
    private var tab: RegisteredHotkey?

    /// Claims the keys that have a handler and releases the rest. Safe to call
    /// repeatedly with the same handlers.
    func update(escape onEscape: (() -> Void)?, tab onTab: (() -> Void)?) {
        escape = adjust(escape, keyCode: Self.escapeKeyCode, handler: onEscape)
        tab = adjust(tab, keyCode: Self.tabKeyCode, handler: onTab)
    }

    func releaseAll() {
        update(escape: nil, tab: nil)
    }

    /// A key another app already claimed exclusively simply stays unclaimed:
    /// the pop-up still works, just without that shortcut.
    private func adjust(_ current: RegisteredHotkey?, keyCode: UInt16, handler: (() -> Void)?) -> RegisteredHotkey? {
        guard let handler else {
            current?.stop()
            return nil
        }
        if let current { return current }
        return try? RegisteredHotkey(keyCode: keyCode, carbonModifiers: 0, onPress: handler)
    }
}
