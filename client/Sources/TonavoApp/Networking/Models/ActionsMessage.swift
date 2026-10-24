import Foundation

struct ActionsMessage: Decodable {
    let type: String
    let transcript: String
    let actions: [ValidatedActionDTO]
    /// Short spoken/display answer, grounded in the real calendar — what the
    /// model actually said, not a generic "Done".
    let reply: String
}
