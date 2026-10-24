import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct PermissionsModelTests {
    @Test func statusChecksNeverRequestAccessOrOpenSettings() {
        let model = PermissionsModel(services: PermissionServices(
            microphoneStatus: { .notDetermined }, requestMicrophone: { Issue.record("Unexpected microphone request") },
            hotkeyAccess: { false }, requestHotkeyAccess: { Issue.record("Unexpected shortcut request") },
            openSettings: { _ in Issue.record("Unexpected Settings launch"); return false }
        ))
        model.refresh()
        #expect(model.microphone == .notDetermined)
        #expect(!model.hotkeyGranted)
    }

    @Test func permissionRequestUsesNativeResultAndAllowsRetryAfterSettingsChange() async {
        var status = MicrophonePermission.notDetermined
        var requests = 0
        let model = PermissionsModel(services: PermissionServices(
            microphoneStatus: { status }, requestMicrophone: { requests += 1; status = .denied },
            hotkeyAccess: { false }, requestHotkeyAccess: {}, openSettings: { _ in true }
        ))
        await model.requestMicrophone()
        #expect(model.microphone == .denied)
        #expect(!model.isRequestingMicrophone)
        await model.requestMicrophone()
        #expect(requests == 1) // denied cannot trigger another native prompt
        status = .authorized
        model.refresh() // returning from System Settings
        #expect(model.microphone == .authorized)
        status = .denied
        model.refresh()
        #expect(model.microphone == .denied) // revocation is not a saved setup flag
    }

    @Test func restrictedMicrophoneDoesNotPrompt() async {
        let model = PermissionsModel(services: PermissionServices(
            microphoneStatus: { .restricted }, requestMicrophone: { Issue.record("Restricted access must not prompt") },
            hotkeyAccess: { false }, requestHotkeyAccess: {}, openSettings: { _ in true }
        ))
        await model.requestMicrophone()
        #expect(model.microphone == .restricted)
    }

    @Test func existingGlobalInputAccessDoesNotTriggerAnAdditionalRequest() {
        let model = PermissionsModel(services: PermissionServices(
            microphoneStatus: { .authorized }, requestMicrophone: {},
            hotkeyAccess: { true }, requestHotkeyAccess: { Issue.record("Access is already granted") },
            openSettings: { _ in true }
        ))
        model.requestHotkey()
        #expect(model.hotkeyGranted)
    }

    @Test func returningFromSettingsReadsActualHotkeyGrantAndRevocation() {
        let access = PermissionTestState()
        let model = PermissionsModel(services: PermissionServices(
            microphoneStatus: { .authorized }, requestMicrophone: {},
            hotkeyAccess: { access.hotkeyGranted }, requestHotkeyAccess: {}, openSettings: { _ in true }
        ))
        model.requestHotkey()
        #expect(!model.hotkeyGranted) // showing a prompt is not a grant
        access.hotkeyGranted = true
        model.refresh()
        #expect(model.hotkeyGranted)
        access.hotkeyGranted = false
        model.refresh()
        #expect(!model.hotkeyGranted)
    }

    @Test func missingAppCanBeRevealedWithoutClaimingPermissionWasGranted() {
        var revealed = false
        let model = PermissionsModel(services: PermissionServices(
            microphoneStatus: { .authorized }, requestMicrophone: {},
            hotkeyAccess: { false }, requestHotkeyAccess: {}, openSettings: { _ in true },
            revealApplication: { revealed = true }
        ))
        model.revealApplication()
        #expect(revealed)
        #expect(!model.hotkeyGranted)
    }

    @Test func settingsTargetsTheRightPermissionAndHandlesLaunchFailure() {
        var panes: [String] = []
        let model = PermissionsModel(services: PermissionServices(
            microphoneStatus: { .denied }, requestMicrophone: {},
            hotkeyAccess: { false }, requestHotkeyAccess: {}, openSettings: { panes.append($0); return false }
        ))
        model.openMicrophoneSettings()
        model.openHotkeySettings()
        #expect(panes == ["Privacy_Microphone", "Privacy_ListenEvent"])
        #expect(model.settingsError != nil)
    }
}
