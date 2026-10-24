import Foundation
import Synchronization

/// AuthenticationServices may invoke its completion on an XPC queue. This
/// bridge has no actor affinity; resuming the continuation returns its caller
/// to the correct actor. Only the first result can complete an attempt.
final class OAuthCallback: Sendable {
    private let continuation: Mutex<CheckedContinuation<URL, any Error>?>

    init(_ continuation: CheckedContinuation<URL, any Error>) {
        self.continuation = Mutex(continuation)
    }

    var completion: @Sendable (URL?, (any Error)?) -> Void {
        { [self] url, error in
            let pending = continuation.withLock { continuation in
                let pending = continuation
                continuation = nil
                return pending
            }
            guard let pending else { return }
            if let error {
                pending.resume(throwing: error)
            } else if let url {
                pending.resume(returning: url)
            } else {
                pending.resume(throwing: OAuthBrowserError.missingCallback)
            }
        }
    }
}
