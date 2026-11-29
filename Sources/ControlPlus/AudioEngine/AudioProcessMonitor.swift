import AppKit
import CoreAudio

/// Event-driven list of audio clients, grouped by the app responsible for them
/// (e.g. Chrome's renderer helpers roll up into Chrome).
final class AudioProcessMonitor {
    struct AudioApp: Equatable {
        /// PID of the responsible (user-facing) process.
        let pid: pid_t
        let name: String
        let bundleID: String?
        /// Every Core Audio process object belonging to this app, sorted.
        var processObjects: [AudioObjectID]
        var isPlaying: Bool
    }

    var onChange: (([pid_t: AudioApp]) -> Void)?

    private var listListener: AudioPropertyListener?
    private var runningListeners: [AudioObjectID: AudioPropertyListener] = [:]
    private var reloadScheduled = false
    private let ownPID = getpid()

    func start() {
        guard listListener == nil else { return }
        listListener = AudioPropertyListener(object: AudioObjects.system,
                                             selector: kAudioHardwarePropertyProcessObjectList) { [weak self] in
            self?.scheduleReload()
        }
        reload()
    }

    func stop() {
        listListener = nil
        runningListeners = [:]
    }

    /// Coalesces bursts of HAL notifications into one rebuild.
    func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.reloadScheduled = false
            self?.reload()
        }
    }

    func reload() {
        guard listListener != nil else { return }
        let objects = AudioObjects.processObjects()
        let alive = Set(objects)

        runningListeners = runningListeners.filter { alive.contains($0.key) }
        for object in objects where runningListeners[object] == nil {
            runningListeners[object] = AudioPropertyListener(object: object,
                                                             selector: kAudioProcessPropertyIsRunningOutput) { [weak self] in
                self?.scheduleReload()
            }
        }

        var apps: [pid_t: AudioApp] = [:]
        for object in objects {
            guard let pid = AudioObjects.pid(ofProcess: object), pid != ownPID else { continue }
            let owner = ResponsibleProcess.pid(for: pid)
            guard owner != ownPID else { continue }
            let playing = AudioObjects.isRunningOutput(object)

            if apps[owner] != nil {
                apps[owner]!.processObjects.append(object)
                apps[owner]!.isPlaying = apps[owner]!.isPlaying || playing
            } else {
                let running = NSRunningApplication(processIdentifier: owner)
                let bundleID = running?.bundleIdentifier ?? AudioObjects.bundleID(ofProcess: object)
                apps[owner] = AudioApp(
                    pid: owner,
                    name: running?.localizedName ?? bundleID ?? "Process \(owner)",
                    bundleID: bundleID,
                    processObjects: [object],
                    isPlaying: playing
                )
            }
        }
        for key in apps.keys { apps[key]!.processObjects.sort() }
        onChange?(apps)
    }
}

/// Maps helper processes to the app macOS considers responsible for them.
enum ResponsibleProcess {
    private typealias Fn = @convention(c) (pid_t) -> pid_t

    // libsystem export used by Activity Monitor; resolved at runtime and optional.
    private static let function: Fn? = {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(rtldDefault, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: Fn.self)
    }()

    static func pid(for pid: pid_t) -> pid_t {
        guard let function else { return pid }
        let owner = function(pid)
        return owner > 0 ? owner : pid
    }
}
