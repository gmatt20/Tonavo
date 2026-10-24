import CoreAudio
import Foundation

/// One Core Audio input-capable device — what the Settings mic picker shows,
/// and what `AudioCapture` resolves a saved preference against.
struct AudioInputDevice: Identifiable, Equatable {
    /// Core Audio's numeric id — not stable across reboots/reconnects, so
    /// never persist this; persist `uid` instead and resolve it back to an
    /// id at capture time via `AudioDeviceLister.deviceID(forUID:)`.
    let id: AudioDeviceID
    let uid: String
    let name: String
    let isBuiltIn: Bool
}

/// Thin Core Audio wrapper for listing/resolving input devices — shared by
/// `AudioCapture` (picking which device to actually capture from) and the
/// Settings screen (showing the user what's available).
enum AudioDeviceLister {
    /// Every currently connected device that can actually act as a
    /// microphone, built-in first.
    static func inputDevices() -> [AudioInputDevice] {
        allDeviceIDs()
            .filter(hasInputStreams)
            .compactMap { deviceID -> AudioInputDevice? in
                guard let uid = uid(for: deviceID) else { return nil }
                let name = name(for: deviceID) ?? "Unknown Microphone"
                return AudioInputDevice(id: deviceID, uid: uid, name: name, isBuiltIn: isBuiltIn(deviceID))
            }
            .sorted { $0.isBuiltIn && !$1.isBuiltIn }
    }

    /// Resolves a persisted device UID back to a live device id — `nil` if
    /// that device isn't currently connected (unplugged, AirPods out of
    /// range), so the caller can fall back to the built-in default.
    static func deviceID(forUID uid: String) -> AudioDeviceID? {
        allDeviceIDs().first { self.uid(for: $0) == uid }
    }

    static func builtInInputDeviceID() -> AudioDeviceID? {
        allDeviceIDs().first { isBuiltIn($0) && hasInputStreams($0) }
    }

    /// The device `AudioCapture` should actually use: the preferred UID if
    /// it's still connected, else the built-in mic, else `nil` (no opinion
    /// — fall back to whatever the system default already is).
    static func resolvedInputDeviceID(preferredUID: String?) -> AudioDeviceID? {
        preferredUID.flatMap(deviceID(forUID:)) ?? builtInInputDeviceID()
    }

    /// The system's current default input device — what `AVAudioEngine`'s
    /// input node actually follows on macOS, regardless of what's set
    /// directly on its own audio unit. See `setSystemDefaultInputDevice`.
    static func systemDefaultInputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr else {
            return nil
        }
        return deviceID
    }

    /// Changes the system's default input device — a global, user-visible
    /// change (same effect as picking it in System Settings > Sound), not
    /// scoped to this one app. `AudioCapture` only does this for the brief
    /// window a capture session is open, and always restores whatever was
    /// set before — the reliable way to pin `AVAudioEngine`'s input on
    /// macOS, where `kAudioOutputUnitProperty_CurrentDevice` set directly
    /// on the engine's own audio unit doesn't consistently override what
    /// device it actually follows.
    @discardableResult
    static func setSystemDefaultInputDevice(_ deviceID: AudioDeviceID) -> Bool {
        var mutableDeviceID = deviceID
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &mutableDeviceID
        )
        return status == noErr
    }

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr else {
            return []
        }
        let deviceCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        guard deviceCount > 0 else { return [] }
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return []
        }
        return deviceIDs
    }

    private static func isBuiltIn(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transportType: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transportType) == noErr else {
            return false
        }
        return transportType == kAudioDeviceTransportTypeBuiltIn
    }

    /// A Mac's "Built-in Output" (speakers) and plenty of output-only
    /// devices otherwise pass every other check — this is what tells a
    /// real microphone apart from them.
    private static func hasInputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
            return false
        }
        let bufferListPointer = UnsafeMutablePointer<AudioBufferList>.allocate(capacity: Int(size))
        defer { bufferListPointer.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, bufferListPointer) == noErr else {
            return false
        }
        let channelCount = UnsafeMutableAudioBufferListPointer(bufferListPointer).reduce(0) { $0 + Int($1.mNumberChannels) }
        return channelCount > 0
    }

    private static func uid(for deviceID: AudioDeviceID) -> String? {
        cfStringProperty(kAudioDevicePropertyDeviceUID, for: deviceID)
    }

    private static func name(for deviceID: AudioDeviceID) -> String? {
        cfStringProperty(kAudioDevicePropertyDeviceNameCFString, for: deviceID)
    }

    /// `Unmanaged<CFString>` rather than a plain `CFString` output
    /// parameter — `AudioObjectGetPropertyData` hands back an owned
    /// reference for a CFString-typed property, and `takeRetainedValue()`
    /// is what correctly accounts for that ownership in Swift.
    private static func cfStringProperty(_ selector: AudioObjectPropertySelector, for deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr, let value else {
            return nil
        }
        return value.takeRetainedValue() as String
    }
}
