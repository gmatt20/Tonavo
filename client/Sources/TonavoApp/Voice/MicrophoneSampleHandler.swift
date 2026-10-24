import AVFoundation

/// Receives only microphone samples. AVFoundation resamples to the server's
/// wire format, so Bluetooth/native sample-rate changes cannot stretch speech.
final class MicrophoneSampleHandler: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    static var audioSettings: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
    }

    private let onChunk: (@Sendable (Data) -> Void)?
    private let onLevels: (@Sendable ([Float]) -> Void)?
    private let onError: @Sendable (String) -> Void

    init(
        onChunk: (@Sendable (Data) -> Void)?,
        onLevels: (@Sendable ([Float]) -> Void)?,
        onError: @escaping @Sendable (String) -> Void
    ) {
        self.onChunk = onChunk
        self.onLevels = onLevels
        self.onError = onError
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        do {
            let data = try Self.pcmData(from: sampleBuffer)
            guard !data.isEmpty else { return }
            onLevels?(Self.levels(in: data))
            onChunk?(data)
        } catch {
            onError(error.localizedDescription)
        }
    }

    /// Validate the actual delivered format before sending headerless PCM.
    /// Copying via Core Media also handles noncontiguous backing buffers.
    static func pcmData(from sampleBuffer: CMSampleBuffer) throws -> Data {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            throw AudioCaptureError.invalidAudioBuffer
        }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        guard format.commonFormat == .pcmFormatInt16,
              format.sampleRate == 16000, format.channelCount == 1,
              format.streamDescription.pointee.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
              let buffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            throw AudioCaptureError.invalidAudioBuffer
        }
        let byteCount = CMSampleBufferGetNumSamples(sampleBuffer) * MemoryLayout<Int16>.size
        guard CMBlockBufferGetDataLength(buffer) == byteCount else {
            throw AudioCaptureError.invalidAudioBuffer
        }
        guard byteCount > 0 else { return Data() }
        var data = Data(count: byteCount)
        let status = data.withUnsafeMutableBytes { bytes in
            CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: byteCount, destination: bytes.baseAddress!)
        }
        guard status == noErr else { throw AudioCaptureError.invalidAudioBuffer }
        return data
    }

    /// Five independent temporal RMS slices, normalized to 0...1. Display
    /// gain belongs in the UI, not in the audio sent for transcription.
    static func levels(in data: Data) -> [Float] {
        let frameCount = data.count / MemoryLayout<Int16>.size
        return data.withUnsafeBytes { bytes in
            (0..<AudioCapture.levelBandCount).map { band in
                let start = band * frameCount / AudioCapture.levelBandCount
                let end = (band + 1) * frameCount / AudioCapture.levelBandCount
                guard end > start else { return 0 }
                var sum: Float = 0
                for frame in start..<end {
                    let sample = bytes.loadUnaligned(fromByteOffset: frame * MemoryLayout<Int16>.size, as: Int16.self)
                    let amplitude = Float(Int16(littleEndian: sample)) / 32768
                    sum += amplitude * amplitude
                }
                return sqrt(sum / Float(end - start))
            }
        }
    }
}
