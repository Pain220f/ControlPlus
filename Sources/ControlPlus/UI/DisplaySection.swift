import SwiftUI

struct DisplaySection: View {
    @EnvironmentObject private var displays: DisplayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionHeader(title: "Displays", systemImage: "sun.max")
                Spacer()
                if displays.isScanning {
                    ProgressView().controlSize(.small)
                }
            }

            if displays.displays.isEmpty && !displays.isScanning {
                Text("No external DDC/CI displays found.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ForEach(displays.displays) { display in
                VStack(alignment: .leading, spacing: 2) {
                    Text(display.name)
                        .font(.callout)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        Image(systemName: "sun.min").foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { display.brightness },
                                set: { displays.setBrightness($0, for: display.id) }
                            ),
                            in: 0...1
                        )
                        .controlSize(.small)
                        PercentLabel(value: display.brightness)
                    }
                }
            }
        }
    }
}
