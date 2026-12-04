import AppKit
import SwiftUI

/// Tonavo's sole application window. Its root switches between onboarding
/// and the dashboard; the floating voice widget has a separate lifecycle.
@MainActor
final class MainWindowController {
    private let appState: AppState
    private let onboarding: OnboardingProgress
    private let connection: CalendarConnectionModel
    private let permissions: PermissionsModel
    private let firstConversation: FirstConversationModel
    private let overlay: OverlayModel
    private let onEndOnboardingConversation: () -> Void
    private let onSignIn: () -> Void
    private let accountActions: AccountSettingsActions
    private let onUndoToggle: (UUID) -> Void
    private let onDeleteHistoryEntry: (UUID) -> Void
    private let onClearHistory: () -> Void
    private let onCalendarModeChange: (CalendarViewMode) -> Void
    private let onCalendarNavigate: (Int) -> Void
    private let onCalendarToday: () -> Void
    private let onCalendarSelectDate: (Date) -> Void
    private let onCalendarOpenDay: (Date) -> Void
    private let onAskRequested: () -> Void
    private let onCreateBlock: @MainActor @Sendable (String, DateInterval) -> Void
    private var window: NSWindow?
    /// What the side panel's buttons do — set by the app before the window shows.
    var assistantActions = AssistantActions()

    init(
        appState: AppState, onboarding: OnboardingProgress, connection: CalendarConnectionModel, permissions: PermissionsModel,
        firstConversation: FirstConversationModel, overlay: OverlayModel, onEndOnboardingConversation: @escaping () -> Void, onSignIn: @escaping () -> Void, accountActions: AccountSettingsActions, onUndoToggle: @escaping (UUID) -> Void,
        onDeleteHistoryEntry: @escaping (UUID) -> Void, onClearHistory: @escaping () -> Void,
        onCalendarModeChange: @escaping (CalendarViewMode) -> Void, onCalendarNavigate: @escaping (Int) -> Void,
        onCalendarToday: @escaping () -> Void, onCalendarSelectDate: @escaping (Date) -> Void, onCalendarOpenDay: @escaping (Date) -> Void, onAskRequested: @escaping () -> Void, onCreateBlock: @escaping @MainActor @Sendable (String, DateInterval) -> Void
    ) {
        self.appState = appState
        self.onboarding = onboarding
        self.connection = connection
        self.permissions = permissions
        self.firstConversation = firstConversation
        self.overlay = overlay
        self.onEndOnboardingConversation = onEndOnboardingConversation
        self.onSignIn = onSignIn
        self.accountActions = accountActions
        self.onUndoToggle = onUndoToggle
        self.onDeleteHistoryEntry = onDeleteHistoryEntry
        self.onClearHistory = onClearHistory
        self.onCalendarModeChange = onCalendarModeChange
        self.onCalendarNavigate = onCalendarNavigate
        self.onCalendarToday = onCalendarToday
        self.onCalendarSelectDate = onCalendarSelectDate
        self.onCalendarOpenDay = onCalendarOpenDay
        self.onAskRequested = onAskRequested
        self.onCreateBlock = onCreateBlock
    }

    func show() {
        if window == nil {
            let hosting = NSHostingView(
                rootView: MainAppView(
                    appState: appState, onboarding: onboarding, connection: connection, permissions: permissions,
                    firstConversation: firstConversation, overlay: overlay, onEndOnboardingConversation: onEndOnboardingConversation,
                    onSignIn: onSignIn, accountActions: accountActions, onUndoToggle: onUndoToggle,
                    onDeleteHistoryEntry: onDeleteHistoryEntry, onClearHistory: onClearHistory,
                    onCalendarModeChange: onCalendarModeChange, onCalendarNavigate: onCalendarNavigate,
                    onCalendarToday: onCalendarToday, onCalendarSelectDate: onCalendarSelectDate, onCalendarOpenDay: onCalendarOpenDay, onAskRequested: onAskRequested, onCreateBlock: onCreateBlock
                )
                .environment(\.assistantActions, assistantActions)
            )
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 960, height: 720),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.title = "Tonavo"
            // The floor the dashboard's collapsed one-column layout actually
            // supports: the 260pt sidebar plus enough room for the schedule
            // controls. Below this the content can only overflow, so don't
            // let the window get there. Keep in step with DashboardView's
            // own minWidth.
            win.contentMinSize = NSSize(width: 680, height: 600)
            // Without this, closing the window (red button) triggers AppKit's
            // default extra release on top of the one this `window` property
            // already owns under ARC — the window deallocates out from under
            // us, and the next `show()` call (e.g. reopening from the Dock)
            // dereferences a dangling pointer. Classic programmatic-NSWindow
            // crash; this property exists specifically to prevent it.
            win.isReleasedWhenClosed = false
            // Traffic lights only — no title text, no distinct bar color.
            // fullSizeContentView lets our own content extend up under
            // where the opaque bar used to be; DashboardView adds top
            // padding so its header clears the traffic lights.
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true
            win.styleMask.insert(.fullSizeContentView)
            win.contentView = hosting
            // Cocoa's automatic window-state restoration persists this
            // window's frame across launches and silently overrides any
            // frame set here on the next launch — we want our own sizing
            // logic to be authoritative every time, not whatever the OS last
            // saved from an earlier, smaller run.
            win.isRestorable = false
            // Fill the whole visible screen (menu bar/Dock excluded) on
            // launch — windowed, not macOS's Full Screen Space mode, so the
            // title bar stays and it's still freely resizable afterward.
            // setFrame (not contentRect in the initializer above) is what
            // sizes the title bar itself into the visible area, not just the
            // content below it.
            if let visible = NSScreen.main?.visibleFrame {
                win.setFrame(visible, display: true)
            } else {
                win.center()
            }
            window = win
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    var hasVisibleWindow: Bool {
        window?.isVisible ?? false
    }
}
