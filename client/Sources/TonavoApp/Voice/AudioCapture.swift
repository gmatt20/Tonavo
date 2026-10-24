import AVFoundation

/// Input-only capture bound to a specific microphone. Unlike AVAudioEngine,
/// this never initializes the default output device or changes system routing.
@MainActor
final class AudioCapture {
    var onChunk: (@Sendable (Data) -> Void)?
    var onLevels: (@Sendable ([Float]) -> Void)?
    var onError: (@Sendable (String) -> Void)?
    nonisolated static let levelBandCount = 5

    private var session: AVCaptureSession?
    private var sampleHandler: MicrophoneSampleHandler?
    private var observers: [NSObjectProtocol] = []
    private var sessionID: UUID?
    // AVFoundation requires a serial delegate queue to preserve sample order.
    private let sampleQueue = DispatchQueue(label: "com.tonavo.microphone.samples")

    /// Resolve the preference on every start so reconnecting a device never
    /// leaves us using a stale Core Audio ID. Automatic never opens Bluetooth.
    func start(preferredDeviceUID: String? = nil) throws {
        guard session == nil else { return }
        guard let selected = AudioDeviceLister.resolvedInputDevice(preferredUID: preferredDeviceUID),
              let device = AVCaptureDevice(uniqueID: selected.uid),
              device.hasMediaType(.audio) else {
            throw AudioCaptureError.noMicrophone
        }

        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = MicrophoneSampleHandler.audioSettings
        let session = AVCaptureSession()
        guard session.canAddInput(input) else { throw AudioCaptureError.unavailableMicrophone }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw AudioCaptureError.unavailableMicrophone }
        session.addOutput(output)

        let id = UUID()
        let handler = MicrophoneSampleHandler(onChunk: onChunk, onLevels: onLevels) { [weak self] message in
            Task { @MainActor in self?.captureFailed(message, sessionID: id) }
        }
        output.setSampleBufferDelegate(handler, queue: sampleQueue)
        self.session = session
        sampleHandler = handler
        sessionID = id
        observeFailure(AVCaptureSession.runtimeErrorNotification, object: session, sessionID: id)
        observeFailure(AVCaptureDevice.wasDisconnectedNotification, object: device, sessionID: id)
        session.startRunning()
        guard session.isRunning else {
            stop()
            throw AudioCaptureError.unavailableMicrophone
        }
    }

    func stop() {
        sessionID = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        guard let session else { return }
        for case let output as AVCaptureAudioDataOutput in session.outputs {
            output.setSampleBufferDelegate(nil, queue: nil)
        }
        session.stopRunning()
        // Finish callbacks before the caller sends __end__ to the server.
        sampleQueue.sync {}
        self.session = nil
        sampleHandler = nil
    }

    private func observeFailure(_ name: Notification.Name, object: AnyObject, sessionID: UUID) {
        let observer = NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] notification in
            let message = (notification.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription
                ?? "The microphone disconnected. Reconnect it or choose another microphone in Settings."
            Task { @MainActor in self?.captureFailed(message, sessionID: sessionID) }
        }
        observers.append(observer)
    }

    private func captureFailed(_ message: String, sessionID: UUID) {
        guard self.sessionID == sessionID else { return }
        stop()
        onError?(message)
    }
}
