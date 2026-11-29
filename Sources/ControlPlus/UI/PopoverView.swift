import SwiftUI

struct PopoverView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Control+").font(.headline)
                Spacer()
            }

            if state.displayToolEnabled {
                DisplaySection()
            }
            if state.audioToolEnabled {
                if state.displayToolEnabled { Divider() }
                AudioSection()
            }
            if !state.displayToolEnabled && !state.audioToolEnabled {
                Text("All tools are turned off. Enable one in Settings below.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Divider()
            FooterView()
        }
        .padding(14)
        .frame(width: 320)
    }
}

struct SectionHeader: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

struct PercentLabel: View {
    let value: Double

    var body: some View {
        Text("\(Int((value * 100).rounded()))%")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(width: 36, alignment: .trailing)
    }
}
