import SwiftUI

/// The app's home window: sign-in status and a running log of what voice
/// commands did. Deliberately not a calendar UI — Google Calendar already
/// solves that; this is just visibility into what Tonavo itself has done.
///
/// Design direction: one confident statement (the wordmark) up top, then
/// quiet, roomy sections beneath it — whitespace and restraint carrying the
/// premium feel rather than density or decoration, brand color spent on
/// exactly one thing per screen instead of scattered as a repeating accent.
struct DashboardView: View {
    @ObservedObject var appState: AppState
    var onSignIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
            header
            settingsCard
            historySection
        }
        .padding(.horizontal, Theme.Spacing.margin)
        .padding(.bottom, Theme.Spacing.margin)
        .padding(.top, 52) // clears the traffic lights floating over a hidden title bar, with room to breathe
        .frame(minWidth: 480, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                TonavoMark(tint: Theme.gold)
                    .frame(width: 40, height: 40)
                    .padding(12)
                    .glassEffect(.regular, in: Circle())
                    .accessibilityHidden(true) // decorative; "Tonavo" text label follows

                Text("Tonavo")
                    .font(Theme.TypeScale.display)
                    .foregroundStyle(Theme.ink)

                Spacer(minLength: 0)
            }

            HStack(spacing: 12) {
                signInStatusPill

                if !appState.isSignedIn {
                    Button("Sign in with Google…", action: onSignIn)
                        .buttonStyle(.glassProminent)
                        .font(Theme.TypeScale.caption)
                }
            }
        }
    }

    private var signInStatusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(appState.isSignedIn ? Color.green : Theme.ink.opacity(0.3))
                .frame(width: 6, height: 6)
            Text(appState.isSignedIn ? "Signed in with Google" : "Not signed in")
                .font(Theme.TypeScale.caption)
        }
        .foregroundStyle(Theme.ink.opacity(0.55))
    }

    private var settingsCard: some View {
        Toggle("Speak responses aloud", isOn: $appState.speakRepliesEnabled)
            .font(Theme.TypeScale.body)
            .toggleStyle(.switch)
            .padding(Theme.Spacing.cardPadding)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recent commands")
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.ink.opacity(0.7))

            if appState.history.isEmpty {
                emptyHistory
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(appState.history) { entry in
                            HistoryRow(entry: entry)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
                .animation(.smooth(duration: 0.3), value: appState.history.map(\.id))
            }
        }
    }

    /// A custom, brand-tinted empty state rather than the system default
    /// `ContentUnavailableView` — its baked-in system-gray icon styling
    /// would fight the jade/gold identity here.
    private var emptyHistory: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.system(size: 22))
                .foregroundStyle(Theme.gold.opacity(0.7))
            Text("Nothing here yet")
                .font(Theme.TypeScale.body.weight(.medium))
                .foregroundStyle(Theme.ink.opacity(0.75))
            Text("Double-press Right Option anywhere to ask Tonavo something.")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.ink.opacity(0.45))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if entry.isError {
                Circle()
                    .fill(Color.red.opacity(0.8))
                    .frame(width: 6, height: 6)
                    .padding(.top, 6)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.transcript)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.ink)
                Text(entry.summary)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(entry.isError ? Color.red.opacity(0.8) : Theme.ink.opacity(0.55))
            }

            Spacer(minLength: 0)

            Text(entry.timestamp, style: .relative)
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.ink.opacity(0.4))
        }
        .padding(Theme.Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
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
