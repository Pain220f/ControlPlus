import CoreAudio
import Foundation

/// Keeps at most one `ProcessTap` per app and rebuilds them when the processes behind an app
/// or the default output device change. Main thread only.
final class ProcessTapManager {
    private var taps: [pid_t: ProcessTap] = [:]

    var activePIDs: [pid_t] { Array(taps.keys) }

    func processObjects(for pid: pid_t) -> [AudioObjectID]? {
        taps[pid]?.processObjects
    }

    /// Creates, updates or rebuilds the tap for `pid`. Gain-only changes never touch Core Audio objects.
    func setGain(_ gain: Float, for pid: pid_t, processObjects: [AudioObjectID]) throws {
        if let tap = taps[pid],
           tap.processObjects == processObjects,
           tap.outputDevice == AudioObjects.defaultOutputDevice() {
            tap.targetGain = gain
            return
        }
        remove(pid)
        taps[pid] = try ProcessTap(processObjects: processObjects, gain: gain)
    }

    func remove(_ pid: pid_t) {
        taps.removeValue(forKey: pid)?.invalidate()
    }

    func removeAll() {
        taps.values.forEach { $0.invalidate() }
        taps.removeAll()
    }

    /// Rebuilds every tap against the current default output device.
    /// Returns the PIDs whose tap could not be recreated (those apps play at 100% again).
    @discardableResult
    func rebuildAll() -> [pid_t: Error] {
        var failures: [pid_t: Error] = [:]
        let current = taps
        taps.removeAll()
        for (pid, tap) in current {
            let gain = tap.targetGain
            let objects = tap.processObjects
            tap.invalidate()
            do {
                taps[pid] = try ProcessTap(processObjects: objects, gain: gain)
            } catch {
                failures[pid] = error
            }
        }
        return failures
    }
}
