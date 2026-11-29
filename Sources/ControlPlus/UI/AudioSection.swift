import AppKit
import SwiftUI

struct AudioSection: View {
    @EnvironmentObject private var audio: AudioMixer
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if audio.permission == .denied {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Audio permission needed").font(.caption)
                    Spacer()
                    Button("Open Settings") { state.openAudioCaptureSettings() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
            if let error = audio.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            if audio.rows.isEmpty {
                Text("No apps playing audio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if audio.rows.count > 4 {
                ScrollView(showsIndicators: false) { list }
                    .frame(height: 230)
            } else {
                list
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(audio.rows) { row in
                AppVolumeRow(row: row)
            }
        }
    }
}

private struct AppVolumeRow: View {
    @EnvironmentObject private var audio: AudioMixer
    let row: AudioMixer.Row

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                AppIcon(pid: row.id)
                RowTitle(text: row.name)
            }
            .help("Double-click to reset to 100%")
            .onTapGesture(count: 2) { audio.reset(row.id) }

            ControlSlider(
                value: row.muted ? 0 : row.volume,
                leadingSymbol: row.muted ? "speaker.slash.fill" : "speaker.fill",
                trailingSymbol: "speaker.wave.3.fill",
                dimmed: row.muted,
                onLeadingTap: { audio.toggleMute(for: row.id) },
                onChange: { audio.setVolume($0, for: row.id) }
            )
        }
    }
}

/// Icon is resolved only while the popover is visible and released with it.
private struct AppIcon: View {
    let pid: pid_t

    var body: some View {
        if let icon = Self.smallIcon(for: pid) {
            Image(nsImage: icon)
                .frame(width: 16, height: 16)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
        }
    }

    /// Renders a 16 pt (32 px @2x) bitmap so the full multi-resolution icon (up to 1024 px)
    /// is never kept around just to be drawn tiny.
    private static func smallIcon(for pid: pid_t) -> NSImage? {
        guard let source = NSRunningApplication(processIdentifier: pid)?.icon else { return nil }
        let size = NSSize(width: 16, height: 16)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        source.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
