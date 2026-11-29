import AppKit
import SwiftUI

struct FooterView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.showSettings {
                settings
            }
            if state.brightnessKeysEnabled && state.displayToolEnabled && !state.accessibilityGranted {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Brightness keys need Accessibility").font(.caption)
                    Spacer()
                    Button("Open Settings") { state.openAccessibilitySettings() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
            HStack {
                Button(state.showSettings ? "Done" : "Settings…") { state.showSettings.toggle() }
                    .buttonStyle(.plain)
                Spacer()
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Quit Control+")
                .keyboardShortcut("q")
            }
            .font(.system(size: 13))
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Display brightness", isOn: $state.displayToolEnabled)
            Toggle("App volume", isOn: $state.audioToolEnabled)
            Toggle("Brightness keys for external displays", isOn: $state.brightnessKeysEnabled)
                .disabled(!state.displayToolEnabled)
            Toggle(
                "Launch at login",
                isOn: Binding(get: { state.launchAtLogin }, set: { state.setLaunchAtLogin($0) })
            )
            if let error = state.launchAtLoginError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .font(.system(size: 12))
    }
}
