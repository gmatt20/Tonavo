import AVFoundation
import Testing
@testable import TonavoApp

struct MicrophoneSampleHandlerTests {
    @Test func preservesSignedPCMBytes() throws {
        let samples: [Int16] = [.min, -16384, 0, 16384, .max]
        let buffer = try makeSampleBuffer(samples: samples)
        let expected = samples.withUnsafeBytes { Data($0) }
        #expect(try MicrophoneSampleHandler.pcmData(from: buffer) == expected)
    }

    @Test(arguments: [8000.0, 24000.0, 44100.0, 48000.0])
    func rejectsNativeAudioThatWasNotResampled(sampleRate: Double) throws {
        let buffer = try makeSampleBuffer(samples: [0, 1, -1], sampleRate: sampleRate)
        #expect(throws: AudioCaptureError.self) {
            try MicrophoneSampleHandler.pcmData(from: buffer)
        }
    }

    @Test func measuresSeparateWaveformSlicesWithoutClippingNegativeFullScale() {
        let samples: [Int16] = [0, 0, 16384, -16384, .min, .min, 8192, -8192, 0, 0]
        let levels = MicrophoneSampleHandler.levels(in: samples.withUnsafeBytes { Data($0) })
        #expect(levels == [0, 0.5, 1, 0.25, 0])
    }

    @Test func handlesEmptyAndShortWaveformBuffers() {
        #expect(MicrophoneSampleHandler.levels(in: Data()) == [0, 0, 0, 0, 0])
        let samples: [Int16] = [.min]
        let levels = MicrophoneSampleHandler.levels(in: samples.withUnsafeBytes { Data($0) })
        #expect(levels.count == 5)
        #expect(levels.allSatisfy { $0.isFinite })
        #expect(levels.last == 1)
    }

    private func makeSampleBuffer(samples: [Int16], sampleRate: Double = 16000) throws -> CMSampleBuffer {
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true
        ))
        let byteCount = samples.count * MemoryLayout<Int16>.size
        var blockBuffer: CMBlockBuffer?
        #expect(CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: byteCount, flags: 0, blockBufferOut: &blockBuffer
        ) == noErr)
        let data = try #require(blockBuffer)
        samples.withUnsafeBytes { bytes in
            #expect(CMBlockBufferReplaceDataBytes(
                with: bytes.baseAddress!, blockBuffer: data, offsetIntoDestination: 0, dataLength: byteCount
            ) == noErr)
        }
        var sampleBuffer: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: data,
            formatDescription: format.formatDescription, sampleCount: samples.count,
            presentationTimeStamp: .zero, packetDescriptions: nil, sampleBufferOut: &sampleBuffer
        )
        #expect(status == noErr)
        let result = try #require(sampleBuffer)
        return result
    }
}
