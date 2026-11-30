import Carbon.HIToolbox

/// Registers only the chosen combination, without observing ordinary keys.
/// A replacement is registered before the previous binding is released.
@MainActor
final class RegisteredHotkey {
    private static var nextID: UInt32 = 0
    private let id: UInt32
    private let onPress: () -> Void
    private var hotkey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var isPressed = false
    private static let signature: OSType = 0x544E4156 // TNAV

    /// A user-chosen shortcut: must include a modifier and avoid reserved keys.
    convenience init(_ combination: ShortcutCombination, onPress: @escaping () -> Void) throws {
        guard combination.isSupported else { throw ShortcutError.unsupported }
        try self.init(keyCode: combination.keyCode, carbonModifiers: combination.carbonModifiers, onPress: onPress)
    }

    /// Any key, with or without modifiers. Only for keys Tonavo claims
    /// briefly and itself (see `PopupKeys`), never for a saved preference.
    init(keyCode: UInt16, carbonModifiers: UInt32, onPress: @escaping () -> Void) throws {
        Self.nextID &+= 1
        id = Self.nextID
        self.onPress = onPress
        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let installed = InstallEventHandler(
            GetApplicationEventTarget(), { @Sendable _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr else { return OSStatus(eventNotHandledErr) }
                let signature = key.signature
                let id = key.id
                let kind = GetEventKind(event)
                // Carbon invokes application event handlers on the main
                // event loop; the borrowed context never crosses threads.
                nonisolated(unsafe) let callbackContext = context
                return MainActor.assumeIsolated {
                    let registration = Unmanaged<RegisteredHotkey>.fromOpaque(callbackContext).takeUnretainedValue()
                    guard signature == RegisteredHotkey.signature, id == registration.id else { return OSStatus(eventNotHandledErr) }
                    if kind == UInt32(kEventHotKeyReleased) {
                        registration.isPressed = false
                    } else if !registration.isPressed {
                        registration.isPressed = true
                        registration.onPress()
                    }
                    return noErr
                }
            }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        guard installed == noErr else { throw ShortcutError.unavailable }
        let status = RegisterEventHotKey(
            UInt32(keyCode), carbonModifiers,
            EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &hotkey
        )
        guard status == noErr else {
            stop()
            throw ShortcutError.unavailable
        }
    }

    func stop() {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let handler { RemoveEventHandler(handler) }
        hotkey = nil
        handler = nil
    }

    isolated deinit { stop() }
}
