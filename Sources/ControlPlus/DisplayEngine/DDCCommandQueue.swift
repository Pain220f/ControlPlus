import CoreGraphics
import Foundation

/// Serialises every DDC/CI transaction onto one queue, keeps at least 50 ms between commands,
/// and coalesces writes so a fast slider drag only sends the latest value per display.
final class DDCCommandQueue {
    static let interCommandDelay: UInt64 = 50_000_000 // ns

    private struct WriteKey: Hashable {
        let display: CGDirectDisplayID
        let code: UInt8
    }

    private struct PendingWrite {
        let service: DDCService
        let code: DDC.VCP
        let value: UInt16
    }

    private let queue = DispatchQueue(label: "ControlPlus.ddc", qos: .userInitiated)
    private let lock = NSLock()
    private var pending: [WriteKey: PendingWrite] = [:]
    private var pendingOrder: [WriteKey] = []
    private var draining = false
    /// Only touched on `queue`.
    private var lastCommand: UInt64 = 0

    /// Queue a write; any not-yet-sent write for the same display + VCP code is replaced.
    func enqueueWrite(_ service: DDCService, display: CGDirectDisplayID, code: DDC.VCP, value: UInt16) {
        let key = WriteKey(display: display, code: code.rawValue)
        lock.lock()
        if pending.updateValue(PendingWrite(service: service, code: code, value: value), forKey: key) == nil {
            pendingOrder.append(key)
        }
        let shouldStart = !draining
        draining = true
        lock.unlock()

        if shouldStart {
            queue.async { [self] in drain() }
        }
    }

    /// Run arbitrary DDC work (reads, probes) on the serial queue, respecting the delay.
    func run(_ work: @escaping () -> Void) {
        queue.async { [self] in
            waitForGap()
            work()
            lastCommand = DispatchTime.now().uptimeNanoseconds
        }
    }

    /// Drop queued writes for displays that disappeared.
    func cancelWrites(except displays: Set<CGDirectDisplayID>) {
        lock.lock()
        pending = pending.filter { displays.contains($0.key.display) }
        pendingOrder.removeAll { !displays.contains($0.display) }
        lock.unlock()
    }

    private func drain() {
        while true {
            lock.lock()
            guard !pendingOrder.isEmpty else {
                draining = false
                lock.unlock()
                return
            }
            let key = pendingOrder.removeFirst()
            let write = pending.removeValue(forKey: key)
            lock.unlock()

            guard let write else { continue }
            waitForGap()
            write.service.write(write.code, value: write.value)
            lastCommand = DispatchTime.now().uptimeNanoseconds
        }
    }

    private func waitForGap() {
        let elapsed = DispatchTime.now().uptimeNanoseconds &- lastCommand
        if lastCommand != 0, elapsed < Self.interCommandDelay {
            usleep(useconds_t((Self.interCommandDelay - elapsed) / 1_000))
        }
    }
}
