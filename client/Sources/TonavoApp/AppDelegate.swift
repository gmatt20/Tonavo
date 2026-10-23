import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let hotkey = HotkeyManager()
    private let audio = AudioCapture()
    private let overlay = OverlayWindowController()
    private var session: VoiceSessionClient?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setUpStatusItem()
        hotkey.onPressStart = { [weak self] in
            Task { @MainActor in self?.beginSession() }
        }
        hotkey.onPressEnd = { [weak self] in
            Task { @MainActor in self?.endSession() }
        }
        hotkey.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkey.stop()
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: "Tonavo")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Quit Tonavo", action: #selector(quit), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func beginSession() {
        overlay.model.transcript = ""
        overlay.model.state = .listening
        overlay.show()

        let client = VoiceSessionClient()
        client.onTranscript = { [weak self] text, _ in
            Task { @MainActor in self?.overlay.model.transcript = text }
        }
        client.onActions = { [weak self] message in
            Task { @MainActor in self?.present(message) }
        }
        client.onError = { [weak self] message in
            Task { @MainActor in self?.overlay.model.state = .error(message) }
        }
        session = client
        client.start(calendarContext: fetchCalendarContext())

        audio.onChunk = { [weak client] data in client?.sendAudioChunk(data) }
        try? audio.start()
    }

    private func endSession() {
        audio.stop()
        overlay.model.state = .working
        session?.end()
    }

    private func present(_ message: ActionsMessage) {
        let needsConfirmation = message.actions.contains { $0.status == "needs_confirmation" }
        let rejected = message.actions.contains { $0.status == "rejected" }
        if rejected {
            overlay.model.state = .error("Couldn't apply one or more actions.")
        } else if needsConfirmation {
            overlay.model.state = .result(summary: "Needs confirmation", undoable: false)
        } else {
            overlay.model.state = .result(summary: "Done", undoable: true)
        }
    }

    /// Placeholder until the client reads live Google Calendar context; for
    /// now the server resolves times against an empty event set.
    private func fetchCalendarContext() -> [String: Any] {
        ["event_ids": []]
    }
}
