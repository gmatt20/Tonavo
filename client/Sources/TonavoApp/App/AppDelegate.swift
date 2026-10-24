import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var signInMenuItem: NSMenuItem?
    private let hotkey = HotkeyManager()
    private let audio = AudioCapture()
    private let overlay = OverlayWindowController()
    private let googleSignIn = GoogleSignInService()
    private let speechOutput = SpeechOutputService()
    private let appState = AppState()
    private var mainWindow: MainWindowController!
    private var session: VoiceSessionClient?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The dashboard is the app's primary presence now (Dock icon, opens
        // on launch); the menu bar hotkey/status item remains a feature
        // alongside it, not the app's only interface.
        NSApp.setActivationPolicy(.regular)
        mainWindow = MainWindowController(appState: appState, onSignIn: { [weak self] in self?.signInWithGoogle() })
        mainWindow.show()

        setUpStatusItem()
        speechOutput.onLevels = { [weak self] levels in
            Task { @MainActor in self?.overlay.model.audioLevels = levels }
        }
        speechOutput.onSpeakingChanged = { [weak self] isSpeaking in
            Task { @MainActor in self?.overlay.model.isSpeaking = isSpeaking }
        }
        overlay.onDismissRequested = { [weak self] in self?.dismissOverlay() }
        overlay.onConfirmRequested = { [weak self] in self?.confirmPendingActions() }
        overlay.onUndoRequested = { [weak self] in self?.undoLastAction() }
        hotkey.onRecordingStart = { [weak self] in
            Task { @MainActor in await self?.beginSession() }
        }
        hotkey.onRecordingStop = { [weak self] in
            Task { @MainActor in self?.endSession() }
        }
        hotkey.isShowingResult = { [weak self] in
            switch self?.overlay.model.state {
            case .result, .error: true
            default: false
            }
        }
        hotkey.isWorking = { [weak self] in self?.overlay.model.state == .working }
        hotkey.onDismiss = { [weak self] in self?.dismissOverlay() }
        hotkey.onCancelAndRestart = { [weak self] in
            Task { @MainActor in self?.cancelAndListenAgain() }
        }
        hotkey.start()
        Task {
            await refreshSignInStatus()
            refreshTodaysPreview()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkey.stop()
    }

    /// Closing the dashboard window must not quit the app — push-to-talk
    /// keeps working from the menu bar regardless.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { mainWindow.show() }
        return true
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: "Tonavo")

        let openWindow = NSMenuItem(title: "Open Tonavo", action: #selector(openMainWindow), keyEquivalent: "")
        openWindow.target = self

        let signIn = NSMenuItem(title: "Sign in with Google…", action: #selector(signInWithGoogle), keyEquivalent: "")
        signIn.target = self

        let menu = NSMenu()
        menu.addItem(openWindow)
        menu.addItem(signIn)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Tonavo", action: #selector(quit), keyEquivalent: "q"))
        item.menu = menu

        statusItem = item
        signInMenuItem = signIn
    }

    @objc private func openMainWindow() {
        mainWindow.show()
    }

    private func refreshSignInStatus() async {
        let isSignedIn = await googleSignIn.currentAccessTokenIfSignedIn() != nil
        appState.isSignedIn = isSignedIn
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
                await refreshSignInStatus()
                refreshTodaysPreview()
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
        client.onStatus = { [weak self] message in
            Task { @MainActor in self?.overlay.model.workingStatus = message }
        }
        client.onActions = { [weak self] message in
            Task { @MainActor in self?.present(message) }
        }
        client.onSpeech = { [weak self] audio in
            Task { @MainActor in self?.speechOutput.play(audio) }
        }
        client.onError = { [weak self, weak client] message in
            Task { @MainActor in self?.fail(message, for: client) }
        }
        session = client
        client.start(accessToken: accessToken, speakRepliesEnabled: appState.speakRepliesEnabled)
    }

    private func startMic(for client: VoiceSessionClient?) {
        guard let client, client === session else { return } // recording already stopped
        overlay.model.state = .listening
        // AudioCapture's tap fires on the real-time audio thread; hop to
        // MainActor before touching VoiceSessionClient, which only holds up
        // its thread-safety contract if nothing reaches it from elsewhere.
        audio.onChunk = { [weak client] data in
            Task { @MainActor in client?.sendAudioChunk(data) }
        }
        audio.onLevels = { [weak self] levels in
            Task { @MainActor in self?.overlay.model.audioLevels = levels }
        }
        try? audio.start()
    }

    private func fail(_ message: String, for client: VoiceSessionClient?) {
        guard client === session else { return }
        audio.stop()
        overlay.model.state = .error(message)
        overlay.model.audioLevels = Array(repeating: 0, count: AudioCapture.levelBandCount)
        appState.history.insert(
            HistoryEntry(transcript: overlay.model.transcript, summary: message, isError: true),
            at: 0
        )
        speakIfEnabled(message)
    }

    private func endSession() {
        guard session != nil else { return } // beginSession bailed out (e.g. not signed in)
        audio.stop()
        overlay.model.state = .working
        overlay.model.workingStatus = "Thinking…" // the default, until the server reports a real step
        overlay.model.audioLevels = Array(repeating: 0, count: AudioCapture.levelBandCount)
        session?.end()
    }

    private func present(_ message: ActionsMessage) {
        let failed = message.actions.contains { $0.status == "failed" || $0.status == "rejected" }
        let needsConfirmation = message.actions.contains { $0.status == "needs_confirmation" }
        let applied = message.actions.contains { $0.status == "applied" }

        let summary = message.reply
        let isError = failed
        let undoable = applied && !needsConfirmation && !failed

        overlay.model.state = isError ? .error(summary) : .result(summary: summary, undoable: undoable)
        overlay.model.pendingConfirmations = message.actions
            .filter { $0.status == "needs_confirmation" }
            .map(\.action)
        overlay.model.pendingUndo = message.actions
            .filter { $0.status == "applied" }
            .compactMap(\.undo)
        appState.history.insert(
            HistoryEntry(transcript: message.transcript, summary: summary, isError: isError),
            at: 0
        )
        // No speakIfEnabled call here: when speech was requested, the server
        // already synthesized it concurrently with applying the actions and
        // it arrives via onSpeech — asking again here would just repeat it.

        if let focusWindow = message.focusWindow {
            refreshCalendarPreview(start: focusWindow.start, end: focusWindow.end)
        }
    }

    /// The Dashboard's calendar preview defaults to today until a command
    /// gives it something more specific to focus on.
    private func refreshTodaysPreview() {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay
        refreshCalendarPreview(start: startOfDay, end: endOfDay)
    }

    /// Updates the Dashboard's calendar preview to a specific window — the
    /// day/week/range the last voice command was actually about.
    private func refreshCalendarPreview(start: Date, end: Date) {
        appState.focusWindowStart = start
        appState.focusWindowEnd = end
        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }
            self.appState.previewEvents = (try? await CalendarAPI.preview(
                start: start, end: end, accessToken: accessToken
            )) ?? []
        }
    }

    /// Applies every action the server held back for confirmation, now that
    /// the user has explicitly approved them via the overlay's Confirm
    /// button — see server/app/routes/actions.py's POST /actions/confirm.
    private func confirmPendingActions() {
        let actions = overlay.model.pendingConfirmations
        guard !actions.isEmpty else { return }
        overlay.model.pendingConfirmations = []

        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }

            var failures: [String] = []
            var undone: [[String: JSONValue]] = []
            for action in actions {
                do {
                    let result = try await ActionsAPI.confirm(action, accessToken: accessToken)
                    if result.status == "applied" {
                        if let undo = result.undo { undone.append(undo) }
                    } else if let reason = result.reason {
                        failures.append(reason)
                    }
                } catch {
                    failures.append("Couldn't reach the Tonavo server.")
                }
            }

            let summary = failures.isEmpty ? "Done." : failures.joined(separator: " ")
            self.overlay.model.state =
                failures.isEmpty ? .result(summary: summary, undoable: !undone.isEmpty) : .error(summary)
            self.overlay.model.pendingUndo = undone
            self.appState.history.insert(
                HistoryEntry(transcript: "Confirmed", summary: summary, isError: !failures.isEmpty),
                at: 0
            )
            self.speakIfEnabled(summary)
        }
    }

    /// Reverses whatever the last applied command (or confirmation) just
    /// did, by replaying each action's own `undo` payload — see
    /// server/app/routes/actions.py's POST /actions/undo.
    private func undoLastAction() {
        let undoActions = overlay.model.pendingUndo
        guard !undoActions.isEmpty else { return }
        overlay.model.pendingUndo = [] // no undo-the-undo

        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }

            var failures: [String] = []
            for undo in undoActions {
                do {
                    let result = try await ActionsAPI.undo(undo, accessToken: accessToken)
                    if result.status != "applied", let reason = result.reason {
                        failures.append(reason)
                    }
                } catch {
                    failures.append("Couldn't reach the Tonavo server.")
                }
            }

            let summary = failures.isEmpty ? "Undone." : failures.joined(separator: " ")
            self.overlay.model.state = failures.isEmpty ? .result(summary: summary, undoable: false) : .error(summary)
            self.appState.history.insert(
                HistoryEntry(transcript: "Undo", summary: summary, isError: !failures.isEmpty),
                at: 0
            )
            self.speakIfEnabled(summary)
            self.refreshCalendarPreview(start: self.appState.focusWindowStart, end: self.appState.focusWindowEnd)
        }
    }

    private func speakIfEnabled(_ text: String) {
        guard appState.speakRepliesEnabled else { return }
        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }
            await self.speechOutput.speak(text, accessToken: accessToken)
        }
    }

    /// Cancels whatever is currently in flight — mic capture, the session
    /// request, a reply still playing — without deciding what happens to
    /// the overlay itself. Shared by dismissing and by cancel-and-restart.
    private func cancelInFlightWork() {
        audio.stop()
        session?.cancel()
        session = nil
        speechOutput.stop()
        overlay.model.audioLevels = Array(repeating: 0, count: AudioCapture.levelBandCount)
        overlay.model.isSpeaking = false
        overlay.model.pendingConfirmations = []
        overlay.model.pendingUndo = []
        overlay.model.workingStatus = "Thinking…"
    }

    /// Clears the overlay and cancels whatever it was showing, so dismissing
    /// never leaves any of it running invisibly in the background.
    private func dismissOverlay() {
        cancelInFlightWork()
        overlay.hide()
        overlay.model.state = .idle
        overlay.model.transcript = ""
    }

    /// Cancels whatever the server was still processing and immediately
    /// starts a fresh listening session in its place — a press while
    /// "working" means "never mind, let me try that again," not "close
    /// this," so the overlay stays visible and just goes straight back to
    /// listening instead of hiding.
    private func cancelAndListenAgain() {
        cancelInFlightWork()
        Task { await beginSession() }
    }
}
