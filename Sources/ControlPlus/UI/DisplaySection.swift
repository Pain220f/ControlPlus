import SwiftUI

struct DisplaySection: View {
    @EnvironmentObject private var displays: DisplayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(displays.displays) { display in
                VStack(alignment: .leading, spacing: 6) {
                    RowTitle(text: display.name)
                    ControlSlider(value: display.brightness) {
                        displays.setBrightness($0, for: display.id)
                    }
                }
            }
            if displays.isScanning && !displays.displays.contains(where: { !$0.isBuiltIn }) {
                Text("Looking for external displays…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if displays.displays.isEmpty {
                Text("No controllable displays.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
