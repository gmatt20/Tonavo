import SwiftUI

/// A local recorder exists only while the user explicitly records a binding.
/// It consumes capture events so app commands don't execute during recording.
struct ShortcutPreferencesView: View {
    @ObservedObject var appState: AppState
    @State private var monitor: Any?
    @State private var pendingModifier: VoiceShortcut?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsRow(
                title: "Voice shortcut", detail: appState.voiceShortcut.startInstruction + ". Press it again to stop and send."
            ) {
                Button(
                    appState.isRecordingShortcut ? "Press your shortcut… (Esc to cancel)" : appState.voiceShortcut.title,
                    action: startRecording
                )
                .buttonStyle(.bordered)
                .accessibilityLabel("Record voice shortcut")
                .accessibilityValue(appState.isRecordingShortcut ? "Recording" : appState.voiceShortcut.title)
            }
            if hasFootnotes { footnotes }
        }
        .onChange(of: appState.isRecordingShortcut) { _, recording in
            if !recording { stopRecording() }
        }
        .onDisappear(perform: stopRecording)
    }

    private var hasFootnotes: Bool {
        appState.isRecordingShortcut || appState.shortcutError != nil || appState.voiceShortcut != .rightOption
    }

    private var footnotes: some View {
        VStack(alignment: .leading, spacing: 6) {
            if appState.isRecordingShortcut {
                Text("Hold ⌘, ⌃ or ⌥ and press another key, or tap Right Option or Right Control.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let error = appState.shortcutError {
                Text(error).font(Theme.TypeScale.caption).foregroundStyle(.red)
            }
            if appState.isRecordingShortcut {
                Button("Cancel recording", action: stopRecording)
                    .buttonStyle(.plain)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else if appState.voiceShortcut != .rightOption {
                Button("Use double-press Right Option", action: restoreDefault)
                    .buttonStyle(.plain)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private func startRecording() {
        guard monitor == nil else { return }
        appState.isRecordingShortcut = true
        appState.shortcutError = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { event in
            let consumed = MainActor.assumeIsolated { capture(event) }
            return consumed ? nil : event
        }
    }

    private func capture(_ event: NSEvent) -> Bool {
        guard appState.isRecordingShortcut else { return false }
        if event.type == .keyDown {
            if event.keyCode == 53 { stopRecording(); return true }
            guard !event.isARepeat else { return true }
            // Saved on key-down: macOS does not reliably deliver the key-up
            // while Command is held, so waiting for it silently set nothing.
            do {
                try appState.setShortcut(.combination(try ShortcutCombination(event: event)))
                stopRecording()
            } catch {
                pendingModifier = nil
                appState.shortcutError = error.localizedDescription
            }
        } else if event.type == .flagsChanged {
            for shortcut in [VoiceShortcut.rightOption, .rightControl] where shortcut.isPress(keyCode: event.keyCode, flags: event.modifierFlags.rawValue) {
                pendingModifier = shortcut
            }
            if let pendingModifier {
                let releasedCode: UInt16 = pendingModifier == .rightOption ? 0x3D : 0x3E
                if event.keyCode == releasedCode, !pendingModifier.isPress(keyCode: event.keyCode, flags: event.modifierFlags.rawValue) {
                    do { try appState.setShortcut(pendingModifier); stopRecording() }
                    catch { appState.shortcutError = error.localizedDescription }
                }
            }
        }
        return true
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pendingModifier = nil
        appState.isRecordingShortcut = false
    }

    private func restoreDefault() {
        try? appState.setShortcut(.rightOption)
    }
}
