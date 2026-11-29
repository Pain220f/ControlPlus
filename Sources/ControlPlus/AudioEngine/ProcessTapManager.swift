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
    ///
    /// A rebuild creates the replacement first and only then destroys the old tap, so the app is
    /// never briefly unmuted at 100%. If the replacement fails, the old tap is kept: the app stays
    /// at its reduced level (or silent) rather than becoming loud.
    func setGain(_ gain: Float, for pid: pid_t, processObjects: [AudioObjectID]) throws {
        if let tap = taps[pid],
           tap.processObjects == processObjects,
           tap.outputDevice == AudioObjects.defaultOutputDevice() {
            tap.targetGain = gain
            return
        }
        let old = taps[pid]
        let replacement = try ProcessTap(processObjects: processObjects, gain: gain, fadeIn: old != nil)
        taps[pid] = replacement
        old?.invalidate()
    }

    func remove(_ pid: pid_t) {
        taps.removeValue(forKey: pid)?.invalidate()
    }

    func removeAll() {
        taps.values.forEach { $0.invalidate() }
        taps.removeAll()
    }

    /// Rebuilds every tap against the current default output device, replacement first.
    /// Returns the PIDs whose tap could not be moved; those keep their old tap, so they stay
    /// quiet (never louder) until the user resets them.
    @discardableResult
    func rebuildAll() -> [pid_t: Error] {
        var failures: [pid_t: Error] = [:]
        for (pid, old) in taps {
            do {
                taps[pid] = try ProcessTap(processObjects: old.processObjects, gain: old.targetGain, fadeIn: true)
                old.invalidate()
            } catch {
                failures[pid] = error
            }
        }
        return failures
    }
}
