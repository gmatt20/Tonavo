import SwiftUI

/// A local recorder exists only while the user explicitly records a binding.
/// It consumes capture events so app commands don't execute during recording.
struct ShortcutPreferencesView: View {
    @ObservedObject var appState: AppState
    @State private var monitor: Any?
    @State private var pendingModifier: VoiceShortcut?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Voice shortcut")
                .font(Theme.TypeScale.title)
            Button(appState.isRecordingShortcut ? "Press your shortcut… (Esc to cancel)" : appState.voiceShortcut.title, action: startRecording)
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityLabel("Record voice shortcut")
                .accessibilityValue(appState.isRecordingShortcut ? "Recording" : appState.voiceShortcut.title)
            Text(appState.voiceShortcut.startInstruction + ". Press it again to stop and send.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)
            if appState.isRecordingShortcut {
                Text("Hold ⌘, ⌃ or ⌥ and press another key, or tap Right Option or Right Control.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(.secondary)
            }
            if let error = appState.shortcutError {
                Text(error).font(Theme.TypeScale.body).foregroundStyle(.red)
            }
            if appState.isRecordingShortcut {
                Button("Cancel recording", action: stopRecording)
                    .buttonStyle(.plain)
            } else if appState.voiceShortcut != .rightOption {
                Button("Use double-press Right Option", action: restoreDefault)
                    .buttonStyle(.plain)
            }
        }
        .onChange(of: appState.isRecordingShortcut) { _, recording in
            if !recording { stopRecording() }
        }
        .onDisappear(perform: stopRecording)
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
