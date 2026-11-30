import Foundation

/// A quick-start request offered in the pop-up. Selecting one fills the text
/// field for the user to finish or send — a starting point, not a canned command.
struct AskSuggestion: Identifiable {
    let title: String
    let command: String
    var id: String { title }

    static let all: [AskSuggestion] = [
        AskSuggestion(title: "Plan my week", command: "Plan my week: "),
        AskSuggestion(title: "What's my day?", command: "What's my day?"),
        AskSuggestion(title: "Find focus time", command: "Find me some focus time"),
        AskSuggestion(title: "What's next?", command: "What's my next meeting?"),
    ]
}
