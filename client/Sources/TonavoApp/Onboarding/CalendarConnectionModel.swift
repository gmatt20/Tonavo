import Foundation

/// Success means a real Calendar API read succeeded, even if it returned no
/// events. An authenticated Supabase session alone is not calendar access.
@MainActor
final class CalendarConnectionModel: ObservableObject {
    @Published private(set) var state: CalendarConnectionState = .idle
    private let checkAccess: () async throws -> Bool
    private let connect: () async throws -> Void
    private var generation = UUID()

    init(checkAccess: @escaping () async throws -> Bool, connect: @escaping () async throws -> Void) {
        self.checkAccess = checkAccess
        self.connect = connect
    }

    func refresh() async {
        guard !state.isBusy else { return }
        let generation = generation
        state = .checking
        do {
            let connected = try await checkAccess()
            guard self.generation == generation else { return }
            state = connected ? .connected : .signedOut
        } catch {
            guard self.generation == generation else { return }
            state = .failed
        }
    }

    func signIn() async {
        guard !state.isBusy else { return }
        let generation = generation
        state = .connecting
        do {
            try await connect()
            guard self.generation == generation else { return }
            let connected = try await checkAccess()
            guard self.generation == generation else { return }
            state = connected ? .connected : .failed
        } catch {
            guard self.generation == generation else { return }
            state = .failed
        }
    }

    func reset() {
        generation = UUID()
        state = .idle
    }
}
