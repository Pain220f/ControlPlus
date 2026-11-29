import AppKit
import SwiftUI

struct AudioSection: View {
    @EnvironmentObject private var audio: AudioMixer
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Apps", systemImage: "speaker.wave.2")

            if audio.permission == .denied {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("System Audio Recording permission is off. Per-app volume needs it.")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Open") { state.openAudioCaptureSettings() }
                        .controlSize(.small)
                }
            }

            if let error = audio.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if audio.rows.isEmpty {
                Text("No apps are playing audio.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(audio.rows) { row in
                            AppVolumeRow(row: row)
                        }
                    }
                }
                .frame(maxHeight: 260)
                .fixedSize(horizontal: false, vertical: audio.rows.count <= 5)
            }
        }
    }
}

private struct AppVolumeRow: View {
    @EnvironmentObject private var audio: AudioMixer
    let row: AudioMixer.Row

    var body: some View {
        HStack(spacing: 8) {
            AppIcon(pid: row.id)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name)
                    .font(.callout)
                    .lineLimit(1)
                    .help(row.bundleID ?? row.name)
                Slider(
                    value: Binding(
                        get: { row.volume },
                        set: { audio.setVolume($0, for: row.id) }
                    ),
                    in: 0...1
                )
                .controlSize(.small)
                .disabled(row.muted)
            }
            Button {
                audio.toggleMute(for: row.id)
            } label: {
                Image(systemName: row.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(row.muted ? Color.red : Color.secondary)
                    .frame(width: 18)
            }
            .buttonStyle(.plain)
            .help(row.muted ? "Unmute" : "Mute")
            PercentLabel(value: row.muted ? 0 : row.volume)
                .onTapGesture(count: 2) { audio.reset(row.id) }
                .help("Double-click to reset to 100%")
        }
    }
}

/// Icon is resolved only while the popover is visible and released with it.
private struct AppIcon: View {
    let pid: pid_t

    var body: some View {
        if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 22, height: 22)
        } else {
            Image(systemName: "app.dashed")
                .frame(width: 22, height: 22)
                .foregroundStyle(.secondary)
        }
    }
}
