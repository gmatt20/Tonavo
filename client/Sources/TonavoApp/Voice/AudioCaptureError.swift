import Foundation

enum AudioCaptureError: LocalizedError {
    case noMicrophone
    case unavailableMicrophone
    case invalidAudioBuffer

    var errorDescription: String? {
        switch self {
        case .noMicrophone:
            "No microphone is available. Connect a microphone and select it in Settings."
        case .unavailableMicrophone:
            "Could not start the microphone. Check microphone access in System Settings or choose another microphone."
        case .invalidAudioBuffer:
            "The microphone returned an unsupported audio format. Try another microphone in Settings."
        }
    }
}
