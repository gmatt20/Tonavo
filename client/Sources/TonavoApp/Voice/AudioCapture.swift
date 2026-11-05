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
    // Where the actually-blocking startRunning()/stopRunning() calls run —
    // never the main thread, never sampleQueue (which must stay free to
    // drain in-flight sample callbacks on stop).
    private let sessionQueue = DispatchQueue(label: "com.tonavo.microphone.session")

    /// Resolve the preference on every start so reconnecting a device never
    /// leaves us using a stale Core Audio ID. Automatic never opens Bluetooth.
    ///
    /// `startRunning()`/`stopRunning()` are documented by Apple as blocking
    /// calls — with a Bluetooth mic (AirPods) that can take a noticeable
    /// beat for HFP routing to settle. Calling them on the main actor
    /// beachballs the whole app right as a command starts or finishes, so
    /// both run on `sessionQueue`, off the main thread.
    func start(preferredDeviceUID: String? = nil) async throws {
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
            Task { @MainActor in await self?.captureFailed(message, sessionID: id) }
        }
        output.setSampleBufferDelegate(handler, queue: sampleQueue)
        self.session = session
        sampleHandler = handler
        sessionID = id
        observeFailure(AVCaptureSession.runtimeErrorNotification, object: session, sessionID: id)
        observeFailure(AVCaptureDevice.wasDisconnectedNotification, object: device, sessionID: id)
        // AVCaptureSession's own contract — not just ours — is that
        // start/stop only ever run one at a time, from one thread at a
        // time; `sessionQueue` holds up that contract, so hopping off the
        // main actor for this single controlled call is safe.
        nonisolated(unsafe) let blockingSession = session
        let started = await sessionQueue.run {
            blockingSession.startRunning()
            return blockingSession.isRunning
        }
        guard started else {
            await stop()
            throw AudioCaptureError.unavailableMicrophone
        }
    }

    func stop() async {
        sessionID = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        guard let session else { return }
        for case let output as AVCaptureAudioDataOutput in session.outputs {
            output.setSampleBufferDelegate(nil, queue: nil)
        }
        nonisolated(unsafe) let blockingSession = session
        await sessionQueue.run { blockingSession.stopRunning() }
        // Finish callbacks before the caller sends __end__ to the server.
        sampleQueue.sync {}
        self.session = nil
        sampleHandler = nil
    }

    private func observeFailure(_ name: Notification.Name, object: AnyObject, sessionID: UUID) {
        let observer = NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] notification in
            let message = (notification.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription
                ?? "The microphone disconnected. Reconnect it or choose another microphone in Settings."
            Task { @MainActor in await self?.captureFailed(message, sessionID: sessionID) }
        }
        observers.append(observer)
    }

    private func captureFailed(_ message: String, sessionID: UUID) async {
        guard self.sessionID == sessionID else { return }
        await stop()
        onError?(message)
    }
}

private extension DispatchQueue {
    /// Bridges a blocking closure onto this queue without blocking the
    /// caller's thread — used only for AVCaptureSession's documented-blocking
    /// start/stop calls, which must never run on the main actor.
    func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            async { continuation.resume(returning: work()) }
        }
    }
}
