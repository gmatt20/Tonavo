import SwiftUI

/// The app's home window: sign-in status and a running log of what voice
/// commands did. Deliberately not a calendar UI — Google Calendar already
/// solves that; this is just visibility into what Tonavo itself has done.
///
/// Design direction, after Reflect/Framer/Lotus/Slush/Lucid/Norrøna: one
/// genuinely large, alive hero statement, then exactly one job per screen
/// state — get connected if you're not, or see your history if you are —
/// instead of every section fighting for attention at once. Same palette as
/// always; boldness comes from scale, motion, and restraint, not new color.
struct DashboardView: View {
    @ObservedObject var appState: AppState
    var onSignIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
            hero

            if appState.isSignedIn {
                settingsRow
                historyJournal
            } else {
                connectCard
            }
        }
        .padding(.horizontal, Theme.Spacing.margin)
        .padding(.bottom, Theme.Spacing.margin)
        .padding(.top, 56) // clears the traffic lights floating over a hidden title bar, with room to breathe
        .frame(minWidth: 520, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface)
    }

    // MARK: - Hero

    private var hero: some View {
        HStack(alignment: .center, spacing: 20) {
            BreathingGlyph()
                .frame(width: 56, height: 56)
                .padding(16)
                .glassEffect(.regular, in: Circle())
                .accessibilityHidden(true) // decorative; the text beside it carries the meaning

            VStack(alignment: .leading, spacing: 2) {
                Text("Tonavo")
                    .font(Theme.TypeScale.display)
                    .foregroundStyle(Theme.ink)
                Text("Your calendar, by voice.")
                    .font(Theme.TypeScale.subtitle)
                    .foregroundStyle(Theme.ink.opacity(0.55))
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Signed out: one job, get connected

    private var connectCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar")
                .font(.system(size: 26))
                .foregroundStyle(Theme.gold)
            Text("Connect your calendar")
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.ink)
            Text("Tonavo needs access to Google Calendar to see what's on your schedule and make changes when you ask.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.ink.opacity(0.6))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 360)
            Button("Sign in with Google…", action: onSignIn)
                .buttonStyle(.glassProminent)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 32)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
    }

    // MARK: - Signed in: settings + history

    private var settingsRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 16))
                .foregroundStyle(Theme.gold)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text("Speak responses aloud")
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.ink)
                Text("Hear Tonavo's replies, not just read them.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.ink.opacity(0.5))
            }

            Spacer(minLength: 0)

            Toggle("", isOn: $appState.speakRepliesEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(Theme.Spacing.cardPadding)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
    }

    private var historyJournal: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text("Recent commands")
                    .font(Theme.TypeScale.title)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                Spacer(minLength: 0)
                signedInStatus
            }

            if appState.history.isEmpty {
                emptyHistory
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(historyGroups, id: \.label) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(group.label.uppercased())
                                    .font(Theme.TypeScale.caption.weight(.semibold))
                                    .foregroundStyle(Theme.ink.opacity(0.4))
                                    .tracking(0.5)

                                LazyVStack(spacing: 10) {
                                    ForEach(group.entries) { entry in
                                        HistoryRow(entry: entry)
                                            .transition(.opacity.combined(with: .move(edge: .top)))
                                    }
                                }
                            }
                        }
                    }
                }
                .animation(.smooth(duration: 0.3), value: appState.history.map(\.id))
            }
        }
    }

    private var signedInStatus: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.green)
                .frame(width: 5, height: 5)
            Text("Connected")
                .font(Theme.TypeScale.caption)
        }
        .foregroundStyle(Theme.ink.opacity(0.4))
    }

    /// Groups history into day sections ("Today", "Yesterday", then a date)
    /// — a journal of what Tonavo has done, not just a flat log.
    private var historyGroups: [(label: String, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: appState.history) { calendar.startOfDay(for: $0.timestamp) }
        return grouped.keys.sorted(by: >).map { day in
            let label: String
            if calendar.isDateInToday(day) {
                label = "Today"
            } else if calendar.isDateInYesterday(day) {
                label = "Yesterday"
            } else {
                label = day.formatted(.dateTime.month(.wide).day())
            }
            return (label, grouped[day] ?? [])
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

/// The brand mark given a slow, continuous breath — alive even at rest,
/// matching the overlay's "Living Glyph" identity instead of sitting static
/// the way a plain logo would.
private struct BreathingGlyph: View {
    @State private var isBreathing = false

    var body: some View {
        TonavoMark(tint: Theme.gold)
            .scaleEffect(isBreathing ? 1.05 : 1.0)
            .onAppear {
                withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                    isBreathing = true
                }
            }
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

#Preview("Signed out") {
    DashboardView(appState: AppState(), onSignIn: {})
}

#Preview("Signed in, empty history") {
    let state = AppState()
    state.isSignedIn = true
    return DashboardView(appState: state, onSignIn: {})
}

#Preview("Signed in, with history") {
    let state = AppState()
    state.isSignedIn = true
    state.history = [
        HistoryEntry(transcript: "Move my 3pm to Thursday", summary: "Done", isError: false),
        HistoryEntry(transcript: "Cancel my meeting", summary: "Needs confirmation", isError: false),
        HistoryEntry(transcript: "What do I have today?", summary: "Couldn't reach the server", isError: true),
    ]
    return DashboardView(appState: state, onSignIn: {})
}
