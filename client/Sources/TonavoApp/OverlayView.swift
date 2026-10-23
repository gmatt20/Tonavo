import SwiftUI

enum OverlayState {
    case idle
    case connecting
    case listening
    case working
    case result(summary: String, undoable: Bool)
    case error(String)
}

final class OverlayModel: ObservableObject {
    @Published var state: OverlayState = .idle
    @Published var transcript: String = ""
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            statusRow
            if !model.transcript.isEmpty {
                Text(model.transcript)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(width: 360, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var statusRow: some View {
        switch model.state {
        case .idle:
            Label("Hold Right Option to talk", systemImage: "mic")
                .foregroundStyle(.secondary)
        case .connecting:
            Label("Connecting…", systemImage: "antenna.radiowaves.left.and.right")
                .foregroundStyle(.secondary)
        case .listening:
            Label("Listening…", systemImage: "waveform")
                .foregroundStyle(.red)
        case .working:
            Label("Thinking…", systemImage: "hourglass")
                .foregroundStyle(.orange)
        case .result(let summary, let undoable):
            HStack {
                Label(summary, systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                if undoable {
                    Button("Undo") {}
                        .buttonStyle(.bordered)
                }
            }
        case .error(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }
}
