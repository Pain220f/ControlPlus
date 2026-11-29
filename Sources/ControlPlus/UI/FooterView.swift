import AppKit
import SwiftUI

struct FooterView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var audio: AudioMixer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if state.showSettings {
                settings
                Divider()
            }
            permissionStatus
            HStack {
                Button {
                    state.showSettings.toggle()
                } label: {
                    Label("Settings", systemImage: state.showSettings ? "chevron.down" : "gearshape")
                }
                .buttonStyle(.borderless)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
                    .keyboardShortcut("q")
            }
            .font(.callout)
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Display brightness tool", isOn: $state.displayToolEnabled)
            Toggle("Per-app volume tool", isOn: $state.audioToolEnabled)
            Toggle("Use brightness keys for external displays", isOn: $state.brightnessKeysEnabled)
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
        .font(.callout)
    }

    @ViewBuilder
    private var permissionStatus: some View {
        VStack(alignment: .leading, spacing: 4) {
            if state.audioToolEnabled {
                StatusLine(
                    title: "System Audio Recording",
                    status: audioStatus.text,
                    color: audioStatus.color,
                    action: audio.permission == .denied ? state.openAudioCaptureSettings : nil
                )
            }
            if state.brightnessKeysEnabled && state.displayToolEnabled {
                StatusLine(
                    title: "Accessibility (brightness keys)",
                    status: state.accessibilityGranted ? "Allowed" : "Required",
                    color: state.accessibilityGranted ? .green : .orange,
                    action: state.accessibilityGranted ? nil : state.openAccessibilitySettings
                )
            }
        }
    }

    private var audioStatus: (text: String, color: Color) {
        switch audio.permission {
        case .authorized: return ("Allowed", .green)
        case .denied: return ("Denied", .red)
        case .unknown: return ("Asked on first use", .secondary)
        }
    }
}

private struct StatusLine: View {
    let title: String
    let status: String
    let color: Color
    let action: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).font(.caption)
            Spacer()
            if let action {
                Button(status, action: action)
                    .buttonStyle(.link)
                    .font(.caption)
            } else {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
