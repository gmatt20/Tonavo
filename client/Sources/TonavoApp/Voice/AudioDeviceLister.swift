import CoreAudio
import Foundation

/// One Core Audio input-capable device — what the Settings mic picker shows,
/// and what `AudioCapture` resolves a saved preference against.
struct AudioInputDevice: Identifiable, Equatable {
    /// Core Audio's numeric id — not stable across reboots/reconnects, so
    /// never persist this; persist `uid` instead and resolve it back to an
    /// id at capture time at the start of each capture session.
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

    /// Prefer the saved microphone while connected, otherwise the built-in.
    static func resolvedInputDevice(preferredUID: String?) -> AudioInputDevice? {
        let devices = inputDevices()
        if let preferredUID, let preferred = devices.first(where: { $0.uid == preferredUID }) {
            return preferred
        }
        // Do not silently open a Bluetooth mic on Macs without a built-in
        // microphone. The user can explicitly choose an external mic instead.
        return devices.first(where: \.isBuiltIn)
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
