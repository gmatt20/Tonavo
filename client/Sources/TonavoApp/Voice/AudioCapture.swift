import AVFoundation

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

    func start() throws {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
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
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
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
