import AudioToolbox
import AVFoundation
import CoreAudio

/// Captures mic audio while a recording session is active and emits 16kHz
/// linear16 PCM chunks, matching the server's Deepgram stream config exactly.
final class AudioCapture {
    var onChunk: ((Data) -> Void)?
    /// Raw RMS amplitude of each buffer, roughly 0...1, split into
    /// `levelBandCount` equal temporal slices — unshaped signal data, one
    /// value per waveform bar, so each bar reflects a genuinely different
    /// moment of the real signal instead of all moving in lockstep off one
    /// overall level. Any gain curve for display belongs in the UI layer.
    var onLevels: (([Float]) -> Void)?
    static let levelBandCount = 5

    private let engine = AVAudioEngine()
    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16000,
        channels: 1,
        interleaved: true
    )!
    private var isRunning = false

    func start() throws {
        // A second installTap on a bus that already has one is a hard
        // AVAudioEngine crash (not a thrown error), so this must never be
        // reached twice in a row without an intervening stop() — guard it
        // here too, not just in whoever's deciding when to call start().
        guard !isRunning else { return }
        isRunning = true

        preferBuiltInMicrophone()

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            isRunning = false
            throw NSError(domain: "AudioCapture", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Could not create audio converter for input format \(inputFormat)"
            ])
        }

        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            self.reportLevels(buffer)

            // Size the output for exactly what this one input buffer can
            // produce, plus headroom — the ratio can round up.
            let ratio = self.targetFormat.sampleRate / inputFormat.sampleRate
            let outCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: self.targetFormat, frameCapacity: outCapacity) else { return }

            // The input block must return this buffer exactly once, then
            // signal "no more data" — otherwise the converter keeps re-asking
            // and re-consumes the same samples to fill outBuffer, producing
            // stretched/duplicated audio instead of silently erroring.
            var hasSuppliedInput = false
            var conversionError: NSError?
            converter.convert(to: outBuffer, error: &conversionError) { _, outStatus in
                if hasSuppliedInput {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                hasSuppliedInput = true
                outStatus.pointee = .haveData
                return buffer
            }
            if conversionError != nil || outBuffer.frameLength == 0 { return }
            if let data = outBuffer.int16ChannelData?[0] {
                let byteCount = Int(outBuffer.frameLength) * MemoryLayout<Int16>.size
                self.onChunk?(Data(bytes: data, count: byteCount))
            }
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            isRunning = false
            input.removeTap(onBus: 0)
            throw error
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// Bluetooth headsets like AirPods only expose a microphone over HFP, a
    /// much lower-bitrate profile than the A2DP profile used for music/video
    /// playback — the instant any app opens that mic, macOS has to downgrade
    /// the whole Bluetooth link, degrading whatever audio is already playing
    /// through the same headset. Explicitly preferring the Mac's own
    /// microphone sidesteps that entirely by never touching the Bluetooth
    /// mic in the first place, rather than just following whatever the
    /// system's current default input happens to be — the same reason
    /// dictation tools like Whisper Flow default to (and recommend) it too.
    /// A no-op, falling back to the system default, if no built-in mic
    /// exists (e.g. a Mac mini/Studio with nothing connected).
    private func preferBuiltInMicrophone() {
        guard var deviceID = Self.builtInInputDeviceID(), let audioUnit = engine.inputNode.audioUnit else { return }
        AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
    }

    private static func builtInInputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr else {
            return nil
        }
        let deviceCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        guard deviceCount > 0 else { return nil }
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return nil
        }
        return deviceIDs.first { isBuiltIn($0) && hasInputStreams($0) }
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

    /// A Mac's "Built-in Output" (speakers) is also transport-type built-in
    /// but has zero input channels — this is what tells the real microphone
    /// apart from it.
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

    private func reportLevels(_ buffer: AVAudioPCMBuffer) {
        guard let onLevels, let channelData = buffer.floatChannelData?[0] else { return }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return }

        let bands = Self.levelBandCount
        let sliceSize = max(1, frameLength / bands)
        var levels: [Float] = []
        levels.reserveCapacity(bands)
        for band in 0..<bands {
            let start = band * sliceSize
            let end = band == bands - 1 ? frameLength : min(frameLength, start + sliceSize)
            guard end > start else { levels.append(0); continue }
            var sum: Float = 0
            for i in start..<end { sum += channelData[i] * channelData[i] }
            levels.append(sqrt(sum / Float(end - start)))
        }
        onLevels(levels)
    }
}
