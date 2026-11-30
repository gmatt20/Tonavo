import SwiftUI

/// Where the user is in setup: a dot per step, the current one stretched and
/// gold, the ones behind it filled.
struct OnboardingProgressDots: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...total, id: \.self) { step in
                Capsule()
                    .fill(step <= current ? Theme.gold : Theme.border)
                    .frame(width: step == current ? 18 : 6, height: 6)
            }
        }
        .animation(.smooth(duration: 0.25), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current) of \(total)")
    }
}

#Preview {
    OnboardingProgressDots(current: 3, total: 7)
        .padding(40)
        .background(Theme.background)
}
