import SwiftUI

/// The one control for the time zone, shared by Settings and onboarding:
/// automatic (follow this Mac) or any named zone.
struct TimeZonePicker: View {
    @ObservedObject var appState: AppState

    private static let identifiers = TimeZone.knownTimeZoneIdentifiers.sorted()

    var body: some View {
        Picker("Time zone", selection: $appState.timeZoneOverride) {
            Text("Automatic").tag(String?.none)
            Divider()
            ForEach(Self.identifiers, id: \.self) { Text($0).tag(String?.some($0)) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }

    /// What the setting currently means, in a sentence.
    static func summary(override: String?, system: TimeZone) -> String {
        override.map { "Using \($0)." } ?? "Following this Mac (\(system.identifier))."
    }
}
