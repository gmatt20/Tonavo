import AppKit

/// The pop-up's window. A borderless window can't take keyboard input unless
/// it says it may; this lets the text field type without activating the app
/// or pulling the user out of whatever they were doing.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
