import SwiftUI

/// One preference and one control set shared by onboarding and Settings.
struct TimeZonePreferencesView: View {
    @ObservedObject var appState: AppState
    @Environment(\.timeZone) private var systemTimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Use my Mac’s time zone", isOn: autoDetectBinding)
                .toggleStyle(.switch)
            Text("Detected: \(systemTimeZone.identifier)")
                .font(Theme.TypeScale.body)
                .foregroundStyle(.secondary)
            if appState.timeZoneOverride != nil {
                Picker("Time zone", selection: overrideBinding) {
                    ForEach(Self.identifiers, id: \.self) { identifier in
                        Text(identifier).tag(identifier)
                    }
                }
            }
        }
    }

    private static let identifiers = TimeZone.knownTimeZoneIdentifiers.sorted()

    private var autoDetectBinding: Binding<Bool> {
        Binding(
            get: { appState.timeZoneOverride == nil },
            set: { appState.timeZoneOverride = $0 ? nil : systemTimeZone.identifier }
        )
    }

    private var overrideBinding: Binding<String> {
        Binding(
            get: { appState.timeZoneOverride ?? systemTimeZone.identifier },
            set: { appState.timeZoneOverride = $0 }
        )
    }
}
