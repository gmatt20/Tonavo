import SwiftUI

/// Settings: what Tonavo has been told to remember about you — interests,
/// where you are, how you like your days — each removable. It lives on this
/// Mac and goes along with each request; the server keeps none of it.
struct MemorySettingsSection: View {
    @ObservedObject var appState: AppState

    var body: some View {
        SettingsGroup(
            title: "What Tonavo knows about you",
            footer: "Tell Tonavo something to remember, like “I’m into AI agents”, or ask it to forget something."
        ) {
            if appState.rememberedFacts.isEmpty {
                SettingsRow(title: "Nothing yet",
                            detail: "Tonavo remembers lasting things you mention, like your interests or where you live.") {
                    EmptyView()
                }
            } else {
                ForEach(appState.rememberedFacts, id: \.self) { fact in
                    SettingsRow(title: fact) {
                        Button("Forget") { appState.forgetFact(fact) }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Forget \(fact)")
                    }
                }
            }
        }
    }
}
