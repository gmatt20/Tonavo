import Foundation

/// A web page the agent read to answer — shown under the reply so a found
/// fact can be checked rather than taken on trust.
struct SourceDTO: Decodable, Identifiable, Equatable {
    let url: URL
    let title: String
    var id: URL { url }
}
