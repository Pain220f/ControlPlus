import AppKit
import CoreAudio

/// Main-thread facade for the per-app volume tool. Taps exist only for apps whose volume is
/// not 100% (or that are muted); everything else costs nothing.
final class AudioMixer: ObservableObject {
    struct Row: Identifiable, Equatable {
        let id: pid_t
        let name: String
        let bundleID: String?
        var volume: Double
        var muted: Bool
    }

    enum Permission { case authorized, denied, unknown }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var permission: Permission = .unknown
    @Published private(set) var lastError: String?

    private struct Override {
        var volume: Double = 1
        var muted = false
        var isNeutral: Bool { volume >= 0.995 && !muted }
        var gain: Float { muted ? 0 : Float(volume) }
    }

    private let monitor = AudioProcessMonitor()
    private let taps = ProcessTapManager()
    private var apps: [pid_t: AudioProcessMonitor.AudioApp] = [:]
    private var overrides: [pid_t: Override] = [:]
    private var defaultOutputListener: AudioPropertyListener?
    private var terminationObserver: NSObjectProtocol?
    private var rebuildWork: DispatchWorkItem?
    private var isRunning = false
    private var requestingPermission = false

    func start() {
        guard !isRunning else { return }
        isRunning = true
        updatePermission()

        monitor.onChange = { [weak self] apps in self?.appsChanged(apps) }
        monitor.start()

        defaultOutputListener = AudioPropertyListener(object: AudioObjects.system,
                                                      selector: kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in
            self?.scheduleRebuild()
        }

        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.forget(app.processIdentifier)
        }
    }

    /// Destroys every tap (restoring all apps to 100%) and stops listening.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        rebuildWork?.cancel()
        taps.removeAll()
        monitor.stop()
        defaultOutputListener = nil
        if let terminationObserver { NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver) }
        terminationObserver = nil
        apps = [:]
        overrides = [:]
        rows = []
        lastError = nil
    }

    func refresh() {
        updatePermission()
        monitor.reload()
    }

    func setVolume(_ volume: Double, for pid: pid_t) {
        var o = overrides[pid] ?? Override()
        o.volume = volume.isFinite ? min(max(volume, 0), 1) : 1
        o.muted = false // dragging the slider unmutes, like the system volume slider
        overrides[pid] = o
        apply(pid)
    }

    func toggleMute(for pid: pid_t) {
        var o = overrides[pid] ?? Override()
        o.muted.toggle()
        overrides[pid] = o
        apply(pid)
    }

    func reset(_ pid: pid_t) {
        overrides[pid] = nil
        apply(pid)
    }

    // MARK: - Private

    private func apply(_ pid: pid_t) {
        defer { rebuildRows() }
        let o = overrides[pid] ?? Override()

        guard !o.isNeutral, let app = apps[pid] else {
            taps.remove(pid)
            if o.isNeutral { overrides[pid] = nil }
            return
        }

        switch permission {
        case .denied:
            // Never create a tap without permission: it would mute the app and deliver silence.
            return
        case .unknown where AudioCapturePermission.isQueryable:
            requestPermission()
            return
        default:
            break
        }

        do {
            try taps.setGain(o.gain, for: pid, processObjects: app.processObjects)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            updatePermission()
        }
    }

    private func requestPermission() {
        guard !requestingPermission else { return }
        requestingPermission = true
        AudioCapturePermission.request { [weak self] granted in
            guard let self else { return }
            self.requestingPermission = false
            self.permission = granted ? .authorized : .denied
            if granted { self.overrides.keys.forEach(self.apply) } else { self.rebuildRows() }
        }
    }

    private func updatePermission() {
        switch AudioCapturePermission.status() {
        case .authorized: permission = .authorized
        case .denied: permission = .denied
        case .unknown: permission = .unknown
        }
    }

    private func appsChanged(_ newApps: [pid_t: AudioProcessMonitor.AudioApp]) {
        apps = newApps
        for pid in Array(overrides.keys) where apps[pid] == nil {
            forget(pid)
        }
        // A helper process started or stopped: the tap must cover the new process set.
        for pid in taps.activePIDs {
            if let app = apps[pid], taps.processObjects(for: pid) != app.processObjects {
                apply(pid)
            }
        }
        rebuildRows()
    }

    private func forget(_ pid: pid_t) {
        taps.remove(pid)
        overrides[pid] = nil
        rebuildRows()
    }

    /// Output device switches (headphones, Bluetooth, ...) arrive as a burst of notifications;
    /// rebuild once the device has settled.
    private func scheduleRebuild() {
        rebuildWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let failures = self.taps.rebuildAll()
            if let pid = failures.keys.first {
                let name = self.apps[pid]?.name ?? "An app"
                self.lastError = "\(name) couldn't move to the new output. Double-click its name to reset."
            } else {
                self.lastError = nil
            }
        }
        rebuildWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func rebuildRows() {
        let visible = apps.values.filter { $0.isPlaying || overrides[$0.pid] != nil }
        let newRows = visible.map { app -> Row in
            let o = overrides[app.pid] ?? Override()
            return Row(id: app.pid, name: app.name, bundleID: app.bundleID, volume: o.volume, muted: o.muted)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if newRows != rows { rows = newRows }
    }
}
