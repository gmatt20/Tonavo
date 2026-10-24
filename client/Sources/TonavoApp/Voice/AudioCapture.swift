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

    /// A fresh engine every session, deliberately — see `selectInputDevice`.
    private var engine: AVAudioEngine?
    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16000,
        channels: 1,
        interleaved: true
    )!
    private var isRunning = false
    /// Whatever the system's default input device was right before this
    /// session changed it — restored the moment the session ends, by
    /// whichever exit path (clean stop, or any error during start()), so a
    /// capture session never leaves System Settings pointed somewhere the
    /// user didn't choose.
    private var previousSystemDefaultInputDeviceID: AudioDeviceID?

    /// `preferredDeviceUID` is the user's Settings pick (`AppState
    /// .selectedMicrophoneUID`), if any — resolved back to a live device
    /// only if that device is actually still connected. Falls back to the
    /// built-in mic (never a Bluetooth device, and never just "whatever's
    /// currently the system default") if there's no preference, or if the
    /// preferred device has been disconnected since it was chosen.
    func start(preferredDeviceUID: String? = nil) throws {
        // A second installTap on a bus that already has one is a hard
        // AVAudioEngine crash (not a thrown error), so this must never be
        // reached twice in a row without an intervening stop() — guard it
        // here too, not just in whoever's deciding when to call start().
        guard !isRunning else { return }
        isRunning = true

        selectInputDevice(preferredUID: preferredDeviceUID)

        // A fresh AVAudioEngine every session — belt-and-suspenders
        // alongside selectInputDevice: a reused engine's input node can
        // already be initialized from whatever device a *previous*
        // session used, which is its own route to the same failure mode.
        let engine = AVAudioEngine()
        self.engine = engine

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            isRunning = false
            self.engine = nil
            restoreSystemDefaultInputDeviceIfNeeded()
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
            self.engine = nil
            restoreSystemDefaultInputDeviceIfNeeded()
            throw error
        }
    }

    func stop() {
        guard isRunning, let engine else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        restoreSystemDefaultInputDeviceIfNeeded()
    }

    /// Bluetooth headsets like AirPods only expose a microphone over HFP, a
    /// much lower-bitrate profile than the A2DP profile used for music/video
    /// playback — the instant any app opens that mic, macOS has to downgrade
    /// the whole Bluetooth link, degrading whatever audio is already playing
    /// through the same headset. Preferring the Mac's own microphone by
    /// default sidesteps that entirely by never touching a Bluetooth mic
    /// unless the user has explicitly chosen one in Settings — the same
    /// reason dictation tools like Whisper Flow default to (and recommend)
    /// it too.
    ///
    /// `AVAudioEngine`'s input node on macOS doesn't reliably honor a
    /// device set directly on its own audio unit
    /// (`kAudioOutputUnitProperty_CurrentDevice`) — in practice it keeps
    /// following the *system's* default input device regardless. The
    /// reliable fix is to briefly change that system default for the
    /// duration of this capture session and restore it the moment the
    /// session ends (`restoreSystemDefaultInputDeviceIfNeeded`) — the same
    /// technique recording apps use, and the reason this is a real,
    /// if brief and self-reverting, change to System Settings > Sound.
    private func selectInputDevice(preferredUID: String?) {
        guard let targetDeviceID = AudioDeviceLister.resolvedInputDeviceID(preferredUID: preferredUID) else { return }
        guard targetDeviceID != AudioDeviceLister.systemDefaultInputDevice() else { return }
        previousSystemDefaultInputDeviceID = AudioDeviceLister.systemDefaultInputDevice()
        AudioDeviceLister.setSystemDefaultInputDevice(targetDeviceID)
    }

    private func restoreSystemDefaultInputDeviceIfNeeded() {
        guard let previous = previousSystemDefaultInputDeviceID else { return }
        previousSystemDefaultInputDeviceID = nil
        AudioDeviceLister.setSystemDefaultInputDevice(previous)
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
