import SwiftUI

/// The app's home window: sign-in status and a running log of what voice
/// commands did. Deliberately not a calendar UI — Google Calendar already
/// solves that; this is just visibility into what Tonavo itself has done.
struct DashboardView: View {
    @ObservedObject var appState: AppState
    var onSignIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            Divider()
            settings
            Divider()
            historyList
        }
        .padding(20)
        .frame(minWidth: 440, minHeight: 480)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Tonavo").font(.title2.bold())
                Text(appState.isSignedIn ? "Signed in with Google" : "Not signed in")
                    .font(.subheadline)
                    .foregroundStyle(appState.isSignedIn ? Color.secondary : Color.orange)
            }
            Spacer()
            if !appState.isSignedIn {
                Button("Sign in with Google…", action: onSignIn)
            }
        }
    }

    private var settings: some View {
        Toggle("Speak responses aloud", isOn: $appState.speakRepliesEnabled)
    }

    private var historyList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent commands").font(.headline)
            if appState.history.isEmpty {
                Text("Double-press Right Option anywhere to try one.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
            } else {
                List(appState.history) { entry in
                    HistoryRow(entry: entry)
                }
                .listStyle(.inset)
            }
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.transcript).font(.body)
            Text(entry.summary)
                .font(.caption)
                .foregroundStyle(entry.isError ? .red : .secondary)
        }
        .padding(.vertical, 4)
    }
}
