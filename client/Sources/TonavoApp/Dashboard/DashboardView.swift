import SwiftUI

/// The app's home window: sign-in status and a running log of what voice
/// commands did. Deliberately not a calendar UI — Google Calendar already
/// solves that; this is just visibility into what Tonavo itself has done.
struct DashboardView: View {
    @ObservedObject var appState: AppState
    var onSignIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            settingsCard
            historySection
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .padding(.top, 40) // clears the traffic lights floating over a hidden title bar
        .frame(minWidth: 460, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            SunMotif(rayCount: 16)
                .fill(Theme.gold)
                .frame(width: 34, height: 34)
                .padding(10)
                .glassEffect(.regular, in: Circle())
                .accessibilityHidden(true) // decorative; "Tonavo" text label follows

            VStack(alignment: .leading, spacing: 3) {
                Text("Tonavo")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                signInStatusPill
            }

            Spacer()

            if !appState.isSignedIn {
                Button("Sign in with Google…", action: onSignIn)
                    .buttonStyle(.glassProminent)
            }
        }
    }

    private var signInStatusPill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(appState.isSignedIn ? Color.green : Theme.gold)
                .frame(width: 6, height: 6)
            Text(appState.isSignedIn ? "Signed in with Google" : "Not signed in")
                .font(.system(size: 12, design: .rounded))
        }
        .foregroundStyle(Theme.ink.opacity(0.65))
    }

    private var settingsCard: some View {
        Toggle("Speak responses aloud", isOn: $appState.speakRepliesEnabled)
            .font(.system(size: 13, design: .rounded))
            .toggleStyle(.switch)
            .padding(14)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent commands")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.ink.opacity(0.7))

            if appState.history.isEmpty {
                Text("Double-press Right Option anywhere to try one.")
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.ink.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(appState.history) { entry in
                            HistoryRow(entry: entry)
                        }
                    }
                }
            }
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(entry.isError ? Color.red.opacity(0.8) : Theme.gold)
                .frame(width: 6, height: 6)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.transcript)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text(entry.summary)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(entry.isError ? Color.red.opacity(0.8) : Theme.ink.opacity(0.55))
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

#Preview("Signed out, empty history") {
    DashboardView(appState: AppState(), onSignIn: {})
}

#Preview("With history") {
    let state = AppState()
    state.isSignedIn = true
    state.history = [
        HistoryEntry(transcript: "Move my 3pm to Thursday", summary: "Done", isError: false),
        HistoryEntry(transcript: "Cancel my meeting", summary: "Needs confirmation", isError: false),
        HistoryEntry(transcript: "What do I have today?", summary: "Couldn't reach the server", isError: true),
    ]
    return DashboardView(appState: state, onSignIn: {})
}
