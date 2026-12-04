import AppKit
import Combine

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
    private let calendarStore = CalendarEventStore()
    private var calendarData: CalendarDataController!
    private var voiceActivityObserver: AnyCancellable?
    private var mainWindow: MainWindowController!
    private let onboarding = OnboardingProgress()
    private let permissions = PermissionsModel(services: .live)
    private let firstConversation = FirstConversationModel()
    private var onboardingAttemptID: UUID?
    private lazy var calendarConnection = CalendarConnectionModel(
        checkAccess: { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.verifyCalendarConnection()
        },
        connect: { [weak self] in
            guard let self else { throw CancellationError() }
            try await self.connectGoogleCalendar()
        }
    )
    private var isRestoringSession = true
    private var isChangingAccount = false
    private var accountGeneration = UUID()
    private var session: VoiceSessionClient?
    /// The "You said" text for the voice session in progress, across its pauses.
    private var transcriptSoFar = TranscriptAccumulator()
    private var conversation = WidgetConversation()
    /// Which `appState.history` entry the overlay's own inline Undo button
    /// currently corresponds to — `nil` whenever the overlay isn't showing
    /// a freshly-applied result (idle, listening, working, or dismissed).
    private var currentHistoryEntryID: UUID?
    /// The side panel's entry for the request in flight.
    private var assistantEntryID: UUID?
    /// When the hotkey was released for the command currently in flight —
    /// the start of the "key release to calendar change" budget
    /// (~1s for a simple command). `nil` whenever nothing is
    /// in flight. Logged, not persisted or sent anywhere.
    private var keyReleaseTime: Date?

    func applicationDidFinishLaunching(_ notification: Notification) {
        calendarData = CalendarDataController(
            appState: appState, store: calendarStore, currentGeneration: { [unowned self] in self.accountGeneration },
            retryDelay: .seconds(15),
            fetchMonth: { [weak self] start, end in
                guard let self, let token = await self.googleSignIn.currentAccessTokenIfSignedIn() else { throw CancellationError() }
                return try await CalendarAPI.preview(start: start, end: end, accessToken: token)
            }
        )
        // Restore the saved session before choosing the first window, so
        // existing users don't briefly see first-run setup on every launch.
        NSApp.setActivationPolicy(.regular)
        mainWindow = MainWindowController(
            appState: appState, onboarding: onboarding, connection: calendarConnection, permissions: permissions,
            firstConversation: firstConversation, overlay: overlay.model,
            onEndOnboardingConversation: { [weak self] in self?.endOnboardingConversation() },
            onSignIn: { [weak self] in self?.signInWithGoogle() },
            accountActions: AccountSettingsActions(
                signOut: { [weak self] in await self?.signOut() },
                deleteAccount: { [weak self] in
                    guard let self else { throw CancellationError() }
                    try await self.deleteAccount()
                },
                showWelcome: { [weak self] in self?.showOnboarding() }
            ),
            onUndoToggle: { [weak self] entryID in self?.toggleUndo(for: entryID) },
            onDeleteHistoryEntry: { [weak self] entryID in self?.deleteHistoryEntry(entryID) },
            onClearHistory: { [weak self] in self?.clearHistory() },
            onCalendarModeChange: { [weak self] mode in
                guard let self else { return }
                self.setCalendarView(mode: mode, anchor: self.anchorForModeSwitch())
            },
            onCalendarNavigate: { [weak self] direction in self?.navigateCalendar(by: direction) },
            onCalendarToday: { [weak self] in
                guard let self else { return }
                self.setCalendarView(mode: self.appState.calendarViewMode, anchor: Date())
            },
            onCalendarSelectDate: { [weak self] date in
                guard let self else { return }
                self.setCalendarView(mode: self.appState.calendarViewMode, anchor: date)
            },
            onCalendarOpenDay: { [weak self] date in self?.setCalendarView(mode: .day, anchor: date) },
            onAskRequested: { [weak self] in self?.showCompose() },
            onCreateBlock: { [weak self] title, interval in self?.createBlockByHand(title: title, interval: interval) }
        )
        mainWindow.assistantActions = AssistantActions(
            submit: { [weak self] text in self?.submitTextCommand(text) },
            confirm: { [weak self] in self?.confirmPendingActions(self?.appState.assistant.latest?.held.map(\.action)) },
            apply: { [weak self] chosen in self?.applyProposals(chosen) },
            acceptPlan: { [weak self] in self?.acceptPlan() },
            removePlanBlock: { [weak self] block in self?.removePlannedBlock(block) },
            pickOpening: { [weak self] slot in self?.bookCandidateSlot(slot) },
            undo: { [weak self] entryID in self?.toggleUndo(for: entryID) }
        )
        setUpStatusItem()
        do { try hotkey.configure(shortcut: appState.voiceShortcut) }
        catch {
            try? appState.setShortcut(.rightOption)
            appState.shortcutError = "Your saved shortcut is unavailable. Right Option is ready; you can choose another in Settings."
        }
        overlay.model.shortcut = appState.voiceShortcut
        overlay.model.timeZoneIdentifier = appState.effectiveTimeZoneIdentifier
        hotkey.isRecordingShortcut = { [weak appState] in appState?.isRecordingShortcut == true }
        hotkey.onExistingShortcutRecorded = { [weak appState] in
            appState?.shortcutError = nil
            appState?.isRecordingShortcut = false
        }
        appState.onShortcutChangeRequested = { [weak self] shortcut in
            guard let self else { throw CancellationError() }
            try self.hotkey.configure(shortcut: shortcut)
            self.dismissOverlay()
            self.overlay.model.shortcut = shortcut
        }
        speechOutput.onLevels = { [weak self] levels in
            Task { @MainActor in self?.overlay.model.audioLevels = levels }
        }
        speechOutput.onSpeakingChanged = { [weak self] isSpeaking in
            Task { @MainActor in self?.overlay.model.isSpeaking = isSpeaking }
        }
        overlay.onDismissRequested = { [weak self] in self?.dismissOverlay() }
        overlay.onConfirmRequested = { [weak self] in self?.confirmPendingActions() }
        overlay.onUndoRequested = { [weak self] in
            guard let self, let entryID = self.currentHistoryEntryID else { return }
            self.toggleUndo(for: entryID)
        }
        overlay.onOpenRequested = { [weak self] in self?.openConversation() }
        overlay.onSubmitTextRequested = { [weak self] text in self?.submitTextCommand(text) }
        // @Published delivers the new value before storing it, so read the value, not `state`.
        voiceActivityObserver = overlay.model.$state.sink { [weak appState] state in
            MainActor.assumeIsolated {
                appState?.isVoiceActive = state == .connecting || state == .listening || state == .working
            }
        }
        overlay.onBeginTypingRequested = { [weak self] in self?.switchToTyping() }
        hotkey.onRecordingStart = { [weak self] in
            Task { @MainActor in await self?.beginSession() }
        }
        hotkey.onRecordingStop = { [weak self] in
            Task { @MainActor in await self?.endSession() }
        }
        hotkey.isShowingResult = { [weak self] in
            guard self?.overlay.isVisible == true else { return false }
            switch self?.overlay.model.state {
            case .result, .error, .compose: return true
            default: return false
            }
        }
        hotkey.shouldCancelAndRestart = { [weak self] in
            guard let self else { return false }
            return self.overlay.model.state == .working || self.overlay.model.isSpeaking
        }
        hotkey.onCancelAndRestart = { [weak self] in
            Task { @MainActor in self?.cancelAndListenAgain() }
        }
        hotkey.start()
        Task {
            await refreshSignInStatus()
            onboarding.prepareForLaunch(isSignedIn: appState.isSignedIn)
            isRestoringSession = false
            if appState.isSignedIn { await refreshPermissions() }
            showPrimaryWindow()
            refreshTodaysPreview()
            refreshHistory()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        permissions.refresh()
        hotkey.start()
        // Back from fixing permissions in the browser or Google Account page.
        if appState.googlePermissions?.needsAttention == true { Task { await refreshPermissions() } }
        // Back from Google Calendar or elsewhere: events may have changed there.
        if appState.isSignedIn { calendarData.refreshIfNeeded() }
    }

    /// The browser returns here (`tonavo://auth-callback`) after Google sign-in.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where googleSignIn.handleCallback(url) {
            showPrimaryWindow()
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
        if !mainWindow.hasVisibleWindow { showPrimaryWindow() }
        return true
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: "Tonavo")

        let openWindow = NSMenuItem(title: "Open Tonavo", action: #selector(openMainWindow), keyEquivalent: "")
        openWindow.target = self

        let signIn = NSMenuItem(title: "Sign in with Google…", action: #selector(signInWithGoogle), keyEquivalent: "")
        signIn.target = self

        let talk = NSMenuItem(title: "Talk to Tonavo…", action: #selector(openConversationToType), keyEquivalent: "")
        talk.target = self

        let menu = NSMenu()
        menu.addItem(openWindow)
        menu.addItem(talk)
        let setup = NSMenuItem(title: "Set Up Tonavo…", action: #selector(showOnboarding), keyEquivalent: "")
        setup.target = self
        menu.addItem(setup)
        menu.addItem(signIn)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Tonavo", action: #selector(quit), keyEquivalent: "q"))
        item.menu = menu

        statusItem = item
        signInMenuItem = signIn
    }

    @objc private func openMainWindow() {
        showPrimaryWindow()
    }

    /// The conversation beside the calendar, with the keyboard in its text field.
    @objc private func openConversationToType() {
        appState.assistant.openToType()
        showPrimaryWindow()
    }

    private func showPrimaryWindow() {
        guard !isRestoringSession else { return }
        mainWindow.show()
    }

    @objc private func showOnboarding() {
        onboarding.showWelcome()
        mainWindow.show()
    }

    private func refreshSignInStatus() async {
        let generation = accountGeneration
        let isSignedIn = await googleSignIn.currentAccessTokenIfSignedIn() != nil
        guard accountGeneration == generation else { return }
        appState.isSignedIn = isSignedIn
        signInMenuItem?.title = isSignedIn ? "Signed in with Google ✓" : "Sign in with Google…"
        signInMenuItem?.isEnabled = !isSignedIn
    }

    @objc private func signInWithGoogle() {
        guard !isChangingAccount else { return }
        Task {
            do {
                try await connectGoogleCalendar()
            } catch {
                overlay.model.state = .error("Couldn’t connect Google Calendar. Check your connection and try again.")
                overlay.show()
            }
        }
    }

    /// Shared by the dashboard and onboarding; OAuth and token storage have
    /// one implementation. Calendar access is verified separately afterwards.
    private func connectGoogleCalendar() async throws {
        guard !isChangingAccount else { throw CancellationError() }
        let (accessToken, googleRefreshToken) = try await googleSignIn.signIn()
        dismissOverlay()
        accountGeneration = UUID()
        appState.clearAccountData()
        calendarData.clear()
        // OAuth succeeded even if storing Calendar credentials needs a
        // retry. Keep auth state accurate without claiming calendar access.
        await refreshSignInStatus()
        if let googleRefreshToken {
            try await AuthAPI.storeGoogleRefreshToken(googleRefreshToken, accessToken: accessToken)
        }
        await refreshPermissions()
        refreshTodaysPreview()
        refreshHistory()
    }

    /// Asks the server which Google permissions the user actually granted, so a
    /// permission unticked on Google's consent screen is named instead of
    /// surfacing later as a generic failure.
    private func refreshPermissions() async {
        let generation = accountGeneration
        guard let token = await googleSignIn.currentAccessTokenIfSignedIn(),
            let dto = try? await PermissionsAPI.fetch(accessToken: token),
            accountGeneration == generation
        else { return }
        appState.googlePermissions = GooglePermissionsStatus(dto)
    }

    private func verifyCalendarConnection() async throws -> Bool {
        await refreshPermissions()
        let generation = accountGeneration
        guard let token = await googleSignIn.currentAccessTokenIfSignedIn() else { return false }
        guard accountGeneration == generation, !isChangingAccount else { throw CancellationError() }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        _ = try await CalendarAPI.preview(start: start, end: end, accessToken: token)
        guard accountGeneration == generation, !isChangingAccount else { throw CancellationError() }
        return true
    }

    private func signOut() async {
        guard !isChangingAccount else { return }
        isChangingAccount = true
        defer { isChangingAccount = false }
        stopAccountWork()
        await googleSignIn.signOut()
        finishAccountRemoval()
    }

    private func deleteAccount() async throws {
        guard !isChangingAccount else { throw CancellationError() }
        isChangingAccount = true
        defer { isChangingAccount = false }
        stopAccountWork()
        let token = try await googleSignIn.currentAccessToken()
        try await AuthAPI.deleteAccount(accessToken: token)
        await googleSignIn.signOut()
        finishAccountRemoval()
    }

    private func stopAccountWork() {
        // Responses already in flight must not restore data after sign-out
        // or after another account signs in.
        accountGeneration = UUID()
        dismissOverlay()
        hotkey.resetRecording()
    }

    private func finishAccountRemoval() {
        appState.clearAccountData()
        calendarData.clear()
        signInMenuItem?.title = "Sign in with Google…"
        signInMenuItem?.isEnabled = true
        calendarConnection.reset()
        onboarding.reset()
        mainWindow.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func beginSession() async {
        guard !isChangingAccount else {
            hotkey.resetRecording()
            return
        }
        // Setup shortcuts must not capture audio behind a permission screen.
        guard onboarding.presentedStep == nil || onboarding.presentedStep == .firstConversation else {
            hotkey.resetRecording()
            return
        }
        permissions.refresh()
        guard permissions.microphone == .authorized else {
            hotkey.resetRecording()
            dismissOverlay()
            onboarding.showMicrophone()
            mainWindow.show()
            return
        }
        let firstAttempt = onboarding.presentedStep == .firstConversation ? firstConversation.beginAttempt() : nil
        onboardingAttemptID = firstAttempt
        conversation.activate()
        let conversationID = conversation.id
        guard let accessToken = await googleSignIn.currentAccessTokenIfSignedIn() else {
            guard conversation.id == conversationID else { return }
            let message = "Sign in with Google from the menu bar first."
            overlay.model.state = .error(message)
            if let firstAttempt { firstConversation.fail(message, attemptID: firstAttempt) }
            hotkey.resetRecording()
            overlay.show()
            return
        }

        guard conversation.id == conversationID else { return }
        assistantEntryID = appState.assistant.begin(said: "", conversationID: conversationID, status: "Listening…")
        overlay.model.transcript = ""
        overlay.model.state = .connecting
        // A new command has nothing to do with whatever Confirm/Undo
        // affordance the previous one left behind — without this, either
        // button could linger on screen through an unrelated new result.
        overlay.model.pendingConfirmations = []
        overlay.model.pendingUndo = []
        appState.highlightedSlots = []
        appState.proposedBlocks = []
        appState.suggestedBlocks = []
        overlay.model.timeZoneIdentifier = appState.effectiveTimeZoneIdentifier
        currentHistoryEntryID = nil
        overlay.show()

        let client = VoiceSessionClient()
        // Mic capture only starts once the server has actually answered —
        // a dead server must never leave the mic listening into the void.
        client.onConnected = { [weak self, weak client] in
            Task { @MainActor in await self?.startMic(for: client) }
        }
        transcriptSoFar = TranscriptAccumulator()
        client.onTranscript = { [weak self, weak client] text, isFinal in
            Task { @MainActor in
                guard let self, let client, client === self.session else { return }
                self.transcriptSoFar.receive(text, isFinal: isFinal)
                self.overlay.model.transcript = self.transcriptSoFar.text
                self.appState.assistant.update(self.assistantEntryID, said: self.transcriptSoFar.text)
            }
        }
        client.onStatus = { [weak self, weak client] message in
            Task { @MainActor in
                guard let self, let client, client === self.session else { return }
                self.overlay.model.workingStatus = message
                self.appState.assistant.update(self.assistantEntryID, status: message)
            }
        }
        client.onActions = { [weak self, weak client] message in
            Task { @MainActor in
                guard let self, let client, client === self.session else { return }
                if let firstAttempt, self.onboarding.presentedStep == .firstConversation {
                    self.firstConversation.receive(message, attemptID: firstAttempt)
                }
                self.conversation.append(ConversationTurn(message: message), conversationID: conversationID)
                self.logKeyReleaseLatency(for: message.transcript)
                await self.present(message, entryID: self.assistantEntryID)
            }
        }
        client.onSpeech = { [weak self, weak client] audio in
            Task { @MainActor in
                guard let self, let client, client === self.session else { return }
                self.speechOutput.play(audio)
            }
        }
        client.onError = { [weak self, weak client] message in
            Task { @MainActor in await self?.fail(message, for: client) }
        }
        session = client
        client.start(
            accessToken: accessToken,
            speakRepliesEnabled: appState.wantsSpokenReplies,
            timeZoneIdentifier: appState.effectiveTimeZoneIdentifier,
            conversation: conversation.turns,
            calendarView: CalendarViewContext(
                mode: appState.calendarViewMode,
                windowStart: appState.focusWindowStart,
                windowEnd: appState.focusWindowEnd
            ),
            profile: appState.rememberedFacts
        )
    }

    private func startMic(for client: VoiceSessionClient?) async {
        guard let client, client === session else { return } // recording already stopped
        overlay.model.state = .listening
        // AudioCapture delivers samples on its serial delegate queue; hop to
        // MainActor before touching VoiceSessionClient, which only holds up
        // its thread-safety contract if nothing reaches it from elsewhere.
        audio.onChunk = { [weak client] data in
            Task { @MainActor in client?.sendAudioChunk(data) }
        }
        audio.onLevels = { [weak self] levels in
            Task { @MainActor in self?.overlay.model.audioLevels = levels }
        }
        audio.onError = { [weak self, weak client] message in
            Task { @MainActor in await self?.microphoneFailed(message, for: client) }
        }
        do {
            try await audio.start(preferredDeviceUID: appState.selectedMicrophoneUID)
        } catch {
            await microphoneFailed(error.localizedDescription, for: client)
        }
    }

    private func microphoneFailed(_ message: String, for client: VoiceSessionClient?) async {
        guard let client, client === session else { return }
        // A lost microphone must not submit a partial command or leave the
        // hotkey thinking it is still recording. Preserve the useful mic error
        // instead of replacing it with the socket's cancellation error.
        client.onError = nil
        client.cancel()
        hotkey.resetRecording()
        await fail(message, for: client)
        if client === session { session = nil }
    }

    private func fail(_ message: String, for client: VoiceSessionClient?) async {
        guard let client, client === session else { return }
        let generation = accountGeneration
        if let onboardingAttemptID, onboarding.presentedStep == .firstConversation {
            firstConversation.fail(message, attemptID: onboardingAttemptID)
        }
        client.onError = nil
        client.cancel()
        session = nil
        hotkey.resetRecording()
        await audio.stop()
        overlay.model.state = .error(message)
        appState.assistant.fail(assistantEntryID, message: message)
        overlay.model.audioLevels = Array(repeating: 0, count: AudioCapture.levelBandCount)
        await persistHistoryEntry(transcript: overlay.model.transcript, summary: message, isError: true, undo: [])
        guard accountGeneration == generation else { return }
        speakIfEnabled(message)
    }

    private func endSession() async {
        guard session != nil else { return } // beginSession bailed out (e.g. not signed in)
        keyReleaseTime = Date() // start of the budget — see logLatencyIfInFlight(_:)
        await audio.stop()
        overlay.model.state = .working
        overlay.model.workingStatus = "Thinking…" // the default, until the server reports a real step
        appState.assistant.update(assistantEntryID, status: "Thinking…")
        overlay.model.audioLevels = Array(repeating: 0, count: AudioCapture.levelBandCount)
        session?.end()
    }

    /// The typed equivalent of a voice command — one HTTP round trip
    /// through the exact same server-side intent pipeline (POST
    /// /commands/text), reusing `present(_:)` so undo, highlighted free-time
    /// slots, history, and the calendar preview all update identically.
    /// Shares the same overlay and widget conversation as voice, so a
    /// typed follow-up to a spoken command (or vice versa) resolves "it"
    /// correctly either way — there's one conversation, not two.
    /// Booking a chosen opening goes back through the ordinary command
    /// pipeline rather than inventing a new action type. The widget
    /// conversation already carries what "it" refers to, so naming the time
    /// is all the model needs — the same path as saying "the afternoon one"
    /// out loud, which is still offered alongside.
    private func bookCandidateSlot(_ slot: CandidateSlotDTO) {
        var style = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day().hour().minute()
        style.timeZone = TimeZone(identifier: appState.effectiveTimeZoneIdentifier) ?? .autoupdatingCurrent
        submitTextCommand("Book it on \(slot.start.formatted(style)).")
    }

    /// The user clicked the pop-up's text field while it was listening: stop
    /// the microphone without sending anything and hand over to typing.
    private func switchToTyping() {
        cancelInFlightWork()
        hotkey.resetRecording()
        overlay.model.transcript = ""
        overlay.model.hasConversationContext = !conversation.turns.isEmpty
        overlay.model.state = .compose
    }

    /// Books a block of time the user shaped on the grid. It goes straight to
    /// the calendar — no language model in the way — and appears at once,
    /// provisionally, then is confirmed (or taken back) when the server answers.
    /// Recorded in the journal like any other change, with its Undo.
    private func createBlockByHand(title: String, interval: DateInterval) {
        guard !isChangingAccount else { return }
        let generation = accountGeneration
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Focus time" : title
        let formatter = ISO8601DateFormatter()
        let provisional = CalendarEventDTO(
            id: "pending-\(UUID().uuidString)", summary: name,
            start: .init(dateTime: formatter.string(from: interval.start), date: nil),
            end: .init(dateTime: formatter.string(from: interval.end), date: nil))
        calendarData.addProvisional(provisional)

        Task { [weak self] in
            guard let self else { return }
            @MainActor func fail(_ message: String) {
                self.calendarData.removeProvisional(id: provisional.id)
                self.overlay.model.state = .error(message)
                self.overlay.show()
            }
            guard let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else {
                return fail("Sign in with Google from the menu bar first.")
            }
            do {
                let block = ProposedBlockDTO(title: name, start: interval.start, end: interval.end)
                let result = try await ActionsAPI.applyPlan([block], accessToken: accessToken)
                guard self.accountGeneration == generation else { return }
                guard result.status == "applied" else { return fail(result.reason ?? "Couldn't add that block.") }
                let range = CalendarTimeFormat.range(from: interval.start, to: interval.end)
                await self.persistHistoryEntry(
                    transcript: "Added “\(name)” by hand", summary: "Added “\(name)”, \(range).", isError: false,
                    undo: result.undo.map { [$0] } ?? [], conversationID: UUID()
                )
                self.calendarData.calendarDidChange()
            } catch {
                guard self.accountGeneration == generation else { return }
                fail("Couldn’t add that block. Check your connection and try again.")
            }
        }
    }

    /// Opens the pop-up for a typed request — unless Tonavo is already
    /// listening or working, which a stray shortcut shouldn't interrupt.
    private func showCompose() {
        guard appState.isSignedIn else { return showPrimaryWindow() }
        switch overlay.model.state {
        case .connecting, .listening, .working: return
        default:
            overlay.model.hasConversationContext = !conversation.turns.isEmpty
            overlay.showCompose()
        }
    }

    private func submitTextCommand(_ text: String) {
        guard !isChangingAccount else { return }
        conversation.activate()
        let conversationID = conversation.id
        let generation = accountGeneration

        overlay.model.transcript = text
        overlay.model.state = .working
        overlay.model.workingStatus = "Thinking…"
        overlay.model.pendingConfirmations = []
        overlay.model.pendingUndo = []
        appState.highlightedSlots = []
        appState.proposedBlocks = []
        appState.suggestedBlocks = []
        overlay.model.timeZoneIdentifier = appState.effectiveTimeZoneIdentifier
        currentHistoryEntryID = nil
        let entryID = appState.assistant.begin(said: text, conversationID: conversationID, status: "Thinking…")
        assistantEntryID = entryID
        if !appState.assistant.isPanelOpen { overlay.show() }

        Task { [weak self] in
            guard let self else { return }
            guard let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else {
                guard self.conversation.id == conversationID else { return }
                self.overlay.model.state = .error("Sign in with Google from the menu bar first.")
                self.appState.assistant.fail(entryID, message: "Sign in with Google from the menu bar first.")
                return
            }
            guard self.accountGeneration == generation, self.conversation.id == conversationID else { return }
            do {
                let message = try await TextCommandAPI.send(
                    transcript: text, accessToken: accessToken, speakRepliesEnabled: self.appState.wantsSpokenReplies,
                    timeZoneIdentifier: self.appState.effectiveTimeZoneIdentifier, conversation: self.conversation.turns,
                    calendarView: CalendarViewContext(
                        mode: self.appState.calendarViewMode,
                        windowStart: self.appState.focusWindowStart, windowEnd: self.appState.focusWindowEnd
                    ),
                    profile: self.appState.rememberedFacts
                )
                guard self.accountGeneration == generation else { return }
                self.conversation.append(ConversationTurn(message: message), conversationID: conversationID)
                if let base64 = message.speechAudioBase64, let audio = Data(base64Encoded: base64) {
                    self.speechOutput.play(audio)
                }
                await self.present(message, entryID: entryID)
            } catch {
                guard self.accountGeneration == generation else { return }
                var failure = "Couldn't reach the Tonavo server."
                if case ServerAPIError.refused(let reason) = error { failure = reason }
                self.overlay.model.state = .error(failure)
                self.appState.assistant.fail(entryID, message: failure)
                await self.persistHistoryEntry(
                    transcript: text, summary: failure, isError: true, undo: [], conversationID: conversationID
                )
                guard self.accountGeneration == generation else { return }
                self.speakIfEnabled(failure)
            }
        }
    }

    private func present(_ message: ActionsMessage, entryID: UUID?) async {
        let generation = accountGeneration
        let failed = message.actions.contains { $0.status == "failed" || $0.status == "rejected" }
        let undoActions = message.actions.filter { $0.status == "applied" }.compactMap(\.undo)

        let summary = message.headlineText
        let isError = failed
        if let memory = message.memory { appState.applyMemory(memory) }
        appState.assistant.finish(entryID, with: message, failed: isError)
        appState.suggestedBlocks = message.proposals.compactMap(\.preview)

        overlay.model.state =
            isError ? .error(summary) : .result(summary: summary, undoable: !undoActions.isEmpty)
        overlay.model.pendingConfirmations = message.actions
            .filter { $0.status == "needs_confirmation" }
            .map(\.action)
        overlay.model.pendingUndo = undoActions
        overlay.model.pendingUndoDirection = .undo
        appState.highlightedSlots = message.actions.flatMap { $0.candidateSlots ?? [] }
        appState.proposedBlocks = message.plannedBlocks
        overlay.model.usageNote = message.usageWarning
        overlay.model.needsReview = !message.proposals.isEmpty || !message.plannedBlocks.isEmpty
            || !appState.highlightedSlots.isEmpty
        overlay.model.hasMore = overlay.model.needsReview || !(message.details ?? "").isEmpty
            || !(message.sources ?? []).isEmpty || message.actions.count > 1

        await persistHistoryEntry(transcript: message.transcript, summary: summary, isError: isError, undo: undoActions)
        // No speakIfEnabled call here: when speech was requested, the server
        // already synthesized it concurrently with applying the actions and
        // it arrives via onSpeech — asking again here would just repeat it.

        guard accountGeneration == generation else { return }
        // Only a command that applied something can have changed the calendar;
        // a pure read must not throw away what is already stored.
        let changedCalendar = message.actions.contains { $0.status == "applied" }
        if changedCalendar { calendarData.invalidate() }
        if let focusWindow = message.focusWindow {
            let shown = CalendarViewMode.shown(for: (focusWindow.start, focusWindow.end))
            calendarData.show(start: shown.window.start, end: shown.window.end, mode: shown.mode)
        } else if changedCalendar {
            calendarData.show(start: appState.focusWindowStart, end: appState.focusWindowEnd, mode: appState.calendarViewMode)
        }
    }

    /// Hydrates the Dashboard's journal from the server — history now lives
    /// in Supabase, not just this session's memory, so it has to be fetched
    /// rather than assumed empty. Called on launch and after signing in.
    private func refreshHistory() {
        let generation = accountGeneration
        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }
            if let entries = try? await HistoryAPI.list(accessToken: accessToken) {
                guard self.accountGeneration == generation else { return }
                self.appState.history = entries.map(HistoryEntry.init(dto:))
            }
        }
    }

    /// Persists a completed command (or confirm/undo batch) as a new
    /// journal entry and mirrors it locally. If the command's own calendar
    /// write already succeeded, a failure here shouldn't hide that result
    /// from the user — it just falls back to a local-only entry with no
    /// undo capability (since there's nothing server-side yet to target).
    private func persistHistoryEntry(
        transcript: String, summary: String, isError: Bool, undo: [[String: JSONValue]], conversationID: UUID? = nil
    ) async {
        let targetConversationID = conversationID ?? conversation.id
        let generation = accountGeneration
        guard let accessToken = await googleSignIn.currentAccessTokenIfSignedIn() else {
            guard accountGeneration == generation else { return }
            appState.history.insert(
                HistoryEntry(transcript: transcript, summary: summary, isError: isError, conversationID: targetConversationID),
                at: 0
            )
            return
        }
        guard accountGeneration == generation else { return }
        do {
            let dto = try await HistoryAPI.create(
                transcript: transcript, summary: summary, isError: isError, undo: undo,
                conversationID: targetConversationID, accessToken: accessToken
            )
            guard accountGeneration == generation else { return }
            let entry = HistoryEntry(dto: dto)
            appState.history.insert(entry, at: 0)
            if conversation.isActive, conversation.id == targetConversationID {
                currentHistoryEntryID = entry.id
                appState.assistant.attachHistory(assistantEntryID, historyEntryID: entry.id)
            }
        } catch {
            guard accountGeneration == generation else { return }
            appState.history.insert(
                HistoryEntry(transcript: transcript, summary: summary, isError: isError, conversationID: targetConversationID),
                at: 0
            )
        }
    }

    /// Removes one entry from the server permanently — the user's own
    /// right to erase a stored conversation, separate from undoing the
    /// calendar action it describes.
    private func deleteHistoryEntry(_ entryID: UUID) {
        let generation = accountGeneration
        appState.history.removeAll { $0.id == entryID }
        if entryID == currentHistoryEntryID {
            currentHistoryEntryID = nil
            overlay.model.pendingUndo = []
        }
        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }
            guard self.accountGeneration == generation else { return }
            try? await HistoryAPI.delete(entryID: entryID.uuidString, accessToken: accessToken)
        }
    }

    /// Erases the user's entire stored journal.
    private func clearHistory() {
        let generation = accountGeneration
        appState.history = []
        currentHistoryEntryID = nil
        overlay.model.pendingUndo = []
        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }
            guard self.accountGeneration == generation else { return }
            try? await HistoryAPI.clear(accessToken: accessToken)
        }
    }

    /// The Dashboard's calendar preview defaults to today until a command
    /// gives it something more specific to focus on.
    private func refreshTodaysPreview() {
        let (start, end) = CalendarViewMode.day.window(containing: Date())
        calendarData.show(start: start, end: end, mode: .day)
    }

    /// A deliberate Day/Week/Month/Year choice from the Settings-style
    /// control on the Dashboard — keeps the current anchor (e.g. switching
    /// from Week to Month while looking at a specific week lands on the
    /// month containing that week's start), not always "today."
    private func setCalendarView(mode: CalendarViewMode, anchor: Date) {
        let (start, end) = mode.window(containing: anchor)
        calendarData.show(start: start, end: end, mode: mode)
    }

    /// Where a new Day/Week/Month shape should land: today when the current
    /// window contains it, so Month → Day opens on today rather than the 1st;
    /// otherwise a date inside what is already on screen.
    private func anchorForModeSwitch(now: Date = Date()) -> Date {
        (appState.focusWindowStart..<appState.focusWindowEnd).contains(now) ? now : appState.focusAnchor
    }

    /// Prev/Next — moves by one unit of the current mode from the current
    /// anchor (a week back from whatever week is showing, a month forward
    /// from whatever month is showing, etc.).
    private func navigateCalendar(by direction: Int) {
        let calendar = Calendar.current
        let nextAnchor = calendar.date(
            byAdding: appState.calendarViewMode.calendarComponent, value: direction, to: appState.focusWindowStart
        ) ?? appState.focusWindowStart
        setCalendarView(mode: appState.calendarViewMode, anchor: nextAnchor)
    }

    /// Applies every action the server held back for confirmation, now that
    /// the user has explicitly approved them via the overlay's Confirm
    /// button — see server/app/routes/actions.py's POST /actions/confirm.
    private func confirmPendingActions(_ chosen: [[String: JSONValue]]? = nil) {
        guard !isChangingAccount else { return }
        let generation = accountGeneration
        let actions = chosen ?? overlay.model.pendingConfirmations
        let conversationID = conversation.id
        let entryID = assistantEntryID
        guard !actions.isEmpty else { return }
        overlay.model.pendingConfirmations = []

        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }

            var failures: [String] = []
            var undone: [[String: JSONValue]] = []
            var outcomes: [ConversationOutcome] = []
            var resolved: [(action: [String: JSONValue], status: String)] = []
            for action in actions {
                guard self.accountGeneration == generation else { return }
                do {
                    let result = try await ActionsAPI.confirm(
                        action, accessToken: accessToken, timeZoneIdentifier: self.appState.effectiveTimeZoneIdentifier
                    )
                    resolved.append((action, result.status))
                    outcomes.append(ConversationOutcome(action: action, status: result.status, reason: result.reason, undo: result.undo))
                    if result.status == "applied" {
                        if let undo = result.undo { undone.append(undo) }
                    } else if let reason = result.reason {
                        failures.append(reason)
                    }
                } catch {
                    resolved.append((action, "failed"))
                    failures.append("Couldn't reach the Tonavo server.")
                }
            }

            guard self.accountGeneration == generation else { return }
            self.appState.assistant.resolve(entryID, results: resolved)
            self.appState.suggestedBlocks = self.appState.assistant.latest?.proposals.compactMap(\.preview) ?? []
            let summary = failures.isEmpty ? "Done." : failures.joined(separator: " ")
            self.conversation.append(ConversationTurn(
                kind: "confirmation", transcript: "Confirmed the pending actions.", reply: summary, outcomes: outcomes
            ), conversationID: conversationID)
            if self.conversation.id == conversationID {
                self.overlay.model.state =
                    failures.isEmpty ? .result(summary: summary, undoable: !undone.isEmpty) : .error(summary)
                self.overlay.model.pendingUndo = undone
                self.overlay.model.pendingUndoDirection = .undo
            }

            // A dismissed widget still needs its successful calendar changes
            // in the journal, without attaching them to a new conversation.
            await self.persistHistoryEntry(
                transcript: "Confirmed", summary: summary, isError: !failures.isEmpty, undo: undone,
                conversationID: conversationID
            )

            if self.conversation.id == conversationID { self.speakIfEnabled(summary) }

            // A confirmed action can change what's on the currently
            // displayed window and/or today, independent of this command's
            // original focus_window (there wasn't a new one here at all).
            self.calendarData.calendarDidChange()
        }
    }

    /// Books a proposed week as one unit, after the user accepted it in the
    /// overlay — see server/app/routes/actions.py's POST /actions/apply-plan.
    /// Everything the planner proposed becomes real at once, with a single
    /// undo that removes it all.
    /// Applies suggestions the agent proposed — all of them, or the one tapped.
    /// Each goes through the same confirm endpoint as a held change.
    private func applyProposals(_ chosen: [ValidatedActionDTO]? = nil) {
        let proposals = chosen ?? appState.assistant.latest?.proposals ?? []
        confirmPendingActions(proposals.map(\.action))
    }

    /// Drops one block from the proposed plan, on the grid and in the list, so
    /// accepting books only what is left.
    private func removePlannedBlock(_ block: ProposedBlockDTO) {
        appState.proposedBlocks.removeAll { $0.id == block.id }
        appState.assistant.removePlanBlock(block)
    }

    private func acceptPlan() {
        guard !isChangingAccount else { return }
        let blocks = appState.proposedBlocks
        guard !blocks.isEmpty else { return }
        let generation = accountGeneration
        let conversationID = conversation.id

        appState.proposedBlocks = []
        overlay.model.state = .working
        let scope = PlanSummary.scope(of: blocks)
        overlay.model.workingStatus = PlanSummary.workingStatus(for: scope)
        appState.assistant.clearPlan()
        let entryID = appState.assistant.begin(
            said: PlanSummary.acceptedTranscript(for: scope), conversationID: conversationID,
            status: PlanSummary.workingStatus(for: scope)
        )
        assistantEntryID = entryID

        Task { [weak self] in
            guard let self else { return }
            guard let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else {
                self.overlay.model.state = .error("Sign in with Google from the menu bar first.")
                self.appState.assistant.fail(entryID, message: "Sign in with Google from the menu bar first.")
                return
            }
            do {
                let result = try await ActionsAPI.applyPlan(blocks, accessToken: accessToken)
                guard self.accountGeneration == generation else { return }
                guard result.status == "applied" else {
                    self.overlay.model.state = .error(result.reason ?? "Couldn't book the plan.")
                    self.appState.assistant.fail(entryID, message: result.reason ?? "Couldn't book the plan.")
                    return
                }
                let undo = result.undo.map { [$0] } ?? []
                let summary = PlanSummary.bookedSummary(count: blocks.count, scope: scope)
                self.appState.assistant.complete(entryID, headline: summary)
                self.conversation.append(ConversationTurn(
                    kind: "confirmation",
                    transcript: PlanSummary.acceptedTranscript(for: scope),
                    reply: summary,
                    outcomes: []
                ), conversationID: conversationID)
                if self.conversation.id == conversationID {
                    self.overlay.model.state = .result(summary: summary, undoable: !undo.isEmpty)
                    self.overlay.model.pendingUndo = undo
                    self.overlay.model.pendingUndoDirection = .undo
                }
                await self.persistHistoryEntry(
                    transcript: PlanSummary.historyTitle(for: scope), summary: summary, isError: false, undo: undo,
                    conversationID: conversationID
                )
                if self.conversation.id == conversationID { self.speakIfEnabled(summary) }
                self.calendarData.calendarDidChange()
            } catch {
                guard self.accountGeneration == generation else { return }
                self.overlay.model.state = .error("Couldn't reach the Tonavo server.")
                self.appState.assistant.fail(entryID, message: "Couldn't reach the Tonavo server.")
            }
        }
    }

    /// Reverses — or, on a second tap, redoes — whatever the given history
    /// entry's command did, by replaying its current `undo` payload. Shared
    /// by the overlay's inline Undo button (for whichever entry it's
    /// currently showing, via `currentHistoryEntryID`) and each history
    /// row's own button, so there's exactly one place this logic lives and
    /// the two can never drift out of sync about an entry's undo state —
    /// see server/app/routes/actions.py's POST /actions/undo.
    private func toggleUndo(for entryID: UUID) {
        guard !isChangingAccount else { return }
        let generation = accountGeneration
        guard let index = appState.history.firstIndex(where: { $0.id == entryID }) else { return }
        let undoActions = appState.history[index].undo
        let conversationID = conversation.id
        let originalTranscript = appState.history[index].transcript
        guard !undoActions.isEmpty else { return }
        let directionBeforehand = appState.history[index].undoDirection
        let nextDirection: UndoDirection = directionBeforehand == .undo ? .redo : .undo

        appState.history[index].undo = [] // no double-tap mid-flight
        if entryID == currentHistoryEntryID { overlay.model.pendingUndo = [] }

        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }

            var failures: [String] = []
            var redone: [[String: JSONValue]] = []
            var outcomes: [ConversationOutcome] = []
            for undo in undoActions {
                guard self.accountGeneration == generation else { return }
                do {
                    let result = try await ActionsAPI.undo(undo, accessToken: accessToken)
                    outcomes.append(ConversationOutcome(action: undo, status: result.status, reason: result.reason, undo: result.undo))
                    if result.status == "applied" {
                        if let next = result.undo { redone.append(next) }
                    } else if let reason = result.reason {
                        failures.append(reason)
                    }
                } catch {
                    failures.append("Couldn't reach the Tonavo server.")
                }
            }

            guard self.accountGeneration == generation else { return }
            let verb = directionBeforehand == .undo ? "Undo" : "Redo"
            self.conversation.append(ConversationTurn(
                kind: directionBeforehand.rawValue,
                transcript: "\(verb): \(originalTranscript)",
                reply: failures.isEmpty ? "\(verb) completed." : failures.joined(separator: " "),
                outcomes: outcomes
            ), conversationID: conversationID)

            // Nothing went through — restore exactly what was there before
            // so the user can just try again, rather than silently losing
            // the ability to undo this entry at all.
            let succeeded = !redone.isEmpty || failures.isEmpty
            let finalUndo = succeeded ? redone : undoActions
            let finalDirection = succeeded ? nextDirection : directionBeforehand

            // Persist the new undo state server-side; a failure here is
            // only the bookkeeping write, not the calendar operation(s)
            // above, so fall back to the locally computed values rather
            // than losing the result of what just actually happened.
            let updated = try? await HistoryAPI.updateUndo(
                entryID: entryID.uuidString, undo: finalUndo, direction: finalDirection.rawValue,
                accessToken: accessToken
            )
            guard self.accountGeneration == generation,
                  let freshIndex = self.appState.history.firstIndex(where: { $0.id == entryID }) else { return }
            if let updated {
                self.appState.history[freshIndex].undo = updated.undo
                self.appState.history[freshIndex].undoDirection = UndoDirection(rawValue: updated.undoDirection) ?? finalDirection
            } else {
                self.appState.history[freshIndex].undo = finalUndo
                self.appState.history[freshIndex].undoDirection = finalDirection
            }

            if entryID == self.currentHistoryEntryID {
                self.overlay.model.pendingUndo = self.appState.history[freshIndex].undo
                self.overlay.model.pendingUndoDirection = self.appState.history[freshIndex].undoDirection
                let verb = directionBeforehand == .undo ? "Undone." : "Redone."
                let summary = failures.isEmpty ? verb : failures.joined(separator: " ")
                self.overlay.model.state =
                    failures.isEmpty ? .result(summary: summary, undoable: succeeded) : .error(summary)
                self.speakIfEnabled(summary)
            }

            self.calendarData.calendarDidChange()
        }
    }

    /// Logs the real "key release to calendar change" latency Tonavo
    /// targets (~1s for a simple command) — hotkey release through STT,
    /// the intent model, and (for a write) the real Google Calendar call,
    /// all inclusive. Debug-only, console-only: a measurement tool for
    /// development, not telemetry sent anywhere.
    private func logKeyReleaseLatency(for transcript: String) {
        #if DEBUG
        guard let keyReleaseTime else { return }
        self.keyReleaseTime = nil
        let elapsedMs = Int(Date().timeIntervalSince(keyReleaseTime) * 1000)
        let label = transcript.count > 60 ? String(transcript.prefix(60)) + "…" : transcript
        print("⏱ Tonavo latency: \(elapsedMs)ms — \"\(label)\"")
        #endif
    }

    private func speakIfEnabled(_ text: String) {
        guard appState.wantsSpokenReplies, appState.isSignedIn else { return }
        let generation = accountGeneration
        Task { [weak self] in
            guard let self, let accessToken = await self.googleSignIn.currentAccessTokenIfSignedIn() else { return }
            guard self.accountGeneration == generation else { return }
            await self.speechOutput.speak(text, accessToken: accessToken)
        }
    }

    /// Cancels whatever is currently in flight — mic capture, the session
    /// request, a reply still playing — without deciding what happens to
    /// the overlay itself. Shared by dismissing and by cancel-and-restart.
    private func endOnboardingConversation() {
        dismissOverlay()
        hotkey.resetRecording()
        firstConversation.reset()
    }

    private func cancelInFlightWork() {
        onboardingAttemptID = nil
        Task { await audio.stop() } // cancelling, not ending — no ordering to preserve
        session?.cancel()
        session = nil
        speechOutput.stop()
        overlay.model.audioLevels = Array(repeating: 0, count: AudioCapture.levelBandCount)
        overlay.model.isSpeaking = false
        overlay.model.pendingConfirmations = []
        overlay.model.pendingUndo = []
        overlay.model.workingStatus = "Thinking…"
        appState.highlightedSlots = []
        appState.proposedBlocks = []
        appState.suggestedBlocks = []
        currentHistoryEntryID = nil
    }

    /// Clears the overlay and cancels whatever it was showing, so dismissing
    /// never leaves any of it running invisibly in the background.
    /// Tapping the pill's reply: the conversation opens beside the calendar,
    /// scrolled to that reply, and the pill steps aside. The conversation
    /// itself carries on — a follow-up still knows what "it" means.
    private func openConversation() {
        appState.assistant.open(focusing: assistantEntryID)
        overlay.hide()
        overlay.model.state = .idle
        showPrimaryWindow()
    }

    private func dismissOverlay() {
        conversation.reset()
        appState.suggestedBlocks = []
        overlay.model.hasConversationContext = false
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
