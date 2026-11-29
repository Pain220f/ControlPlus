import SwiftUI

struct PopoverView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if state.displayToolEnabled {
                DisplaySection()
            }
            if state.audioToolEnabled {
                if state.displayToolEnabled { Divider() }
                AudioSection()
            }
            if !state.displayToolEnabled && !state.audioToolEnabled {
                Text("All tools are off.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Divider()
            FooterView()
        }
        .padding(16)
        .frame(width: 300)
    }
}

/// Bold row title, matching Control Center's module labels.
struct RowTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
    }
}
