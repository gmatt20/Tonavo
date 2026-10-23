import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var signInMenuItem: NSMenuItem?
    private let hotkey = HotkeyManager()
    private let audio = AudioCapture()
    private let overlay = OverlayWindowController()
    private let googleSignIn = GoogleSignInService()
    private var session: VoiceSessionClient?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setUpStatusItem()
        hotkey.onPressStart = { [weak self] in
            Task { @MainActor in await self?.beginSession() }
        }
        hotkey.onPressEnd = { [weak self] in
            Task { @MainActor in self?.endSession() }
        }
        hotkey.start()
        Task { await refreshSignInMenuItem() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkey.stop()
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: "Tonavo")

        let signIn = NSMenuItem(title: "Sign in with Google…", action: #selector(signInWithGoogle), keyEquivalent: "")
        signIn.target = self

        let menu = NSMenu()
        menu.addItem(signIn)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Tonavo", action: #selector(quit), keyEquivalent: "q"))
        item.menu = menu

        statusItem = item
        signInMenuItem = signIn
    }

    private func refreshSignInMenuItem() async {
        let isSignedIn = await googleSignIn.currentAccessTokenIfSignedIn() != nil
        signInMenuItem?.title = isSignedIn ? "Signed in with Google ✓" : "Sign in with Google…"
        signInMenuItem?.isEnabled = !isSignedIn
    }

    @objc private func signInWithGoogle() {
        Task {
            do {
                let (accessToken, googleRefreshToken) = try await googleSignIn.signIn()
                if let googleRefreshToken {
                    try await AuthAPI.storeGoogleRefreshToken(googleRefreshToken, accessToken: accessToken)
                }
                await refreshSignInMenuItem()
            } catch {
                overlay.model.state = .error("Google sign-in failed: \(error.localizedDescription)")
                overlay.show()
            }
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func beginSession() async {
        guard let accessToken = await googleSignIn.currentAccessTokenIfSignedIn() else {
            overlay.model.state = .error("Sign in with Google from the menu bar first.")
            overlay.show()
            return
        }

        overlay.model.transcript = ""
        overlay.model.state = .connecting
        overlay.show()

        let client = VoiceSessionClient()
        // Mic capture only starts once the server has actually answered —
        // a dead server must never leave the mic listening into the void.
        client.onConnected = { [weak self, weak client] in
            Task { @MainActor in self?.startMic(for: client) }
        }
        client.onTranscript = { [weak self] text, _ in
            Task { @MainActor in self?.overlay.model.transcript = text }
        }
        client.onActions = { [weak self] message in
            Task { @MainActor in self?.present(message) }
        }
        client.onError = { [weak self, weak client] message in
            Task { @MainActor in self?.fail(message, for: client) }
        }
        session = client
        client.start(accessToken: accessToken)
    }

    private func startMic(for client: VoiceSessionClient?) {
        guard let client, client === session else { return } // hotkey already released
        overlay.model.state = .listening
        audio.onChunk = { [weak client] data in client?.sendAudioChunk(data) }
        try? audio.start()
    }

    private func fail(_ message: String, for client: VoiceSessionClient?) {
        guard client === session else { return }
        audio.stop()
        overlay.model.state = .error(message)
    }

    private func endSession() {
        guard session != nil else { return } // beginSession bailed out (e.g. not signed in)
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
}
