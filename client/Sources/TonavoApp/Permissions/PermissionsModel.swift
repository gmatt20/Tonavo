import Foundation

/// Permission grants are always read from macOS, never persisted as setup
/// flags. Refreshing on app activation handles returns from System Settings.
@MainActor
final class PermissionsModel: ObservableObject {
    @Published private(set) var microphone: MicrophonePermission
    @Published private(set) var hotkeyGranted: Bool
    @Published private(set) var isRequestingMicrophone = false
    @Published private(set) var settingsError: String?
    private let services: PermissionServices

    init(services: PermissionServices) {
        self.services = services
        microphone = services.microphoneStatus()
        hotkeyGranted = services.hotkeyAccess()
    }

    func refresh() {
        microphone = services.microphoneStatus()
        hotkeyGranted = services.hotkeyAccess()
    }

    func requestMicrophone() async {
        guard !isRequestingMicrophone else { return }
        refresh()
        guard microphone == .notDetermined else { return }
        isRequestingMicrophone = true
        defer { isRequestingMicrophone = false }
        await services.requestMicrophone()
        refresh()
    }

    func requestHotkey() {
        refresh()
        guard !hotkeyGranted else { return }
        services.requestHotkeyAccess()
        refresh()
    }

    func openMicrophoneSettings() {
        openSettings("Privacy_Microphone")
    }

    func openHotkeySettings() {
        openSettings("Privacy_ListenEvent")
    }

    func revealApplication() {
        services.revealApplication()
    }

    private func openSettings(_ pane: String) {
        settingsError = services.openSettings(pane) ? nil : "Open System Settings, then Privacy & Security, to update Tonavo’s access."
    }
}
