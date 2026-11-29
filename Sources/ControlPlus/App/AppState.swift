import AppKit
import ApplicationServices
import ServiceManagement

/// Top-level coordinator: owns both engines and the persisted tool toggles.
final class AppState: ObservableObject {
    let displays = DisplayManager()
    let audio = AudioMixer()
    private let keyTap = BrightnessKeyTap()
    private let defaults = UserDefaults.standard

    private enum Key {
        static let displayTool = "displayToolEnabled"
        static let audioTool = "audioToolEnabled"
        static let brightnessKeys = "brightnessKeysEnabled"
    }

    @Published var displayToolEnabled: Bool {
        didSet {
            defaults.set(displayToolEnabled, forKey: Key.displayTool)
            applyDisplayTool()
        }
    }

    @Published var audioToolEnabled: Bool {
        didSet {
            defaults.set(audioToolEnabled, forKey: Key.audioTool)
            audioToolEnabled ? audio.start() : audio.stop()
        }
    }

    @Published var brightnessKeysEnabled: Bool {
        didSet {
            defaults.set(brightnessKeysEnabled, forKey: Key.brightnessKeys)
            applyBrightnessKeys(prompt: brightnessKeysEnabled)
        }
    }

    /// UI-only state kept here (not in a SwiftUI @State) so the package builds with just the
    /// Command Line Tools, which ship without the SwiftUI macro plugins.
    @Published var showSettings = false
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var launchAtLoginError: String?

    init() {
        defaults.register(defaults: [
            Key.displayTool: true,
            Key.audioTool: true,
            Key.brightnessKeys: false,
        ])
        displayToolEnabled = defaults.bool(forKey: Key.displayTool)
        audioToolEnabled = defaults.bool(forKey: Key.audioTool)
        brightnessKeysEnabled = defaults.bool(forKey: Key.brightnessKeys)

        keyTap.handler = { [weak self] up in
            self?.displays.handleBrightnessKey(up: up) ?? false
        }

        applyDisplayTool()
        if audioToolEnabled { audio.start() }
        applyBrightnessKeys(prompt: false)
    }

    func popoverWillOpen() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        accessibilityGranted = AXIsProcessTrusted()
        if brightnessKeysEnabled && !keyTap.isRunning { applyBrightnessKeys(prompt: false) }
        if displayToolEnabled { displays.refreshBrightness() }
        if audioToolEnabled { audio.refresh() }
    }

    func shutdown() {
        keyTap.stop()
        audio.stop()
        displays.stop()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openAccessibilitySettings() {
        Self.openSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    func openAudioCaptureSettings() {
        Self.openSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")
    }

    private static func openSettings(_ url: String) {
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }

    private func applyDisplayTool() {
        if displayToolEnabled {
            displays.start()
        } else {
            displays.stop()
        }
        // Key interception only makes sense while the display tool is active.
        if brightnessKeysEnabled { applyBrightnessKeys(prompt: false) }
    }

    private func applyBrightnessKeys(prompt: Bool) {
        guard brightnessKeysEnabled && displayToolEnabled else {
            keyTap.stop()
            return
        }
        // Accessibility is requested only when the user turns this toggle on.
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(options)
        if accessibilityGranted { keyTap.start() }
    }
}
