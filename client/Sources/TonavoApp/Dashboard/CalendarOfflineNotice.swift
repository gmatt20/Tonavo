import SwiftUI

/// Shown while the calendar can't be refreshed: what is on screen is the last
/// saved copy, and Tonavo keeps trying on its own.
struct CalendarOfflineNotice: View {
    var body: some View {
        Label("Can’t reach Tonavo. Showing your saved calendar — retrying.", systemImage: "wifi.slash")
            .font(Theme.TypeScale.caption)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, Theme.Spacing.margin)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    CalendarOfflineNotice()
        .frame(width: 600)
        .background(Theme.background)
}
