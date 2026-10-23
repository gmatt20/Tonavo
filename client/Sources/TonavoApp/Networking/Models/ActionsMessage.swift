import Foundation

struct ActionsMessage: Decodable {
    let type: String
    let transcript: String
    let actions: [ValidatedActionDTO]
}
