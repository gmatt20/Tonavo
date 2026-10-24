import AppKit
import AVFoundation

/// Preview/test dependencies never invoke system prompts or open Settings.
@MainActor
struct PermissionServices {
    var microphoneStatus: @MainActor () -> MicrophonePermission
    var requestMicrophone: @MainActor () async -> Void
    var hotkeyAccess: @MainActor () -> Bool
    var requestHotkeyAccess: @MainActor () -> Void
    var openSettings: @MainActor (_ pane: String) -> Bool
    var revealApplication: @MainActor () -> Void = {}

    static let live = PermissionServices(
        microphoneStatus: { MicrophonePermission(AVCaptureDevice.authorizationStatus(for: .audio)) },
        requestMicrophone: { _ = await AVCaptureDevice.requestAccess(for: .audio) },
        hotkeyAccess: { HotkeyAccess.isGranted },
        requestHotkeyAccess: HotkeyAccess.request,
        openSettings: { pane in
            guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return false }
            return NSWorkspace.shared.open(url)
        },
        revealApplication: {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
    )

    static func preview(microphone: MicrophonePermission = .authorized, hotkey: Bool = true) -> PermissionServices {
        PermissionServices(
            microphoneStatus: { microphone }, requestMicrophone: {},
            hotkeyAccess: { hotkey }, requestHotkeyAccess: {}, openSettings: { _ in true }
        )
    }
}
