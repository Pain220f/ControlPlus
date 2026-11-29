import Foundation
import IOKit

/// One external display's DDC/CI channel. Every method blocks and must only be called on
/// `DDCCommandQueue`'s serial queue.
final class DDCService {
    private let service: IOAVServiceRef
    private var useLegacyReadChecksum = false

    init(service: IOAVServiceRef) {
        self.service = service
    }

    @discardableResult
    func write(_ code: DDC.VCP, value: UInt16) -> Bool {
        var packet = DDC.setVCP(code, value: value)
        for attempt in 0..<3 {
            if send(&packet) { return true }
            usleep(useconds_t(10_000 * (attempt + 1)))
        }
        return false
    }

    func read(_ code: DDC.VCP) -> DDC.VCPValue? {
        for attempt in 0..<4 {
            // Alternate checksum framing on every other attempt and keep whichever works.
            let legacy = attempt % 2 == 0 ? useLegacyReadChecksum : !useLegacyReadChecksum
            var request = DDC.getVCP(code, legacyChecksum: legacy)
            guard send(&request) else {
                usleep(20_000)
                continue
            }
            // The display needs time to prepare the reply (MCCS recommends >= 40 ms).
            usleep(40_000)

            var reply = [UInt8](repeating: 0, count: DDC.replyLength)
            let status = reply.withUnsafeMutableBytes { buffer in
                IOAVServiceReadI2C(service, DDC.chipAddress, UInt32(DDC.hostAddress),
                                   buffer.baseAddress!, UInt32(buffer.count))
            }
            if status == kIOReturnSuccess, let value = DDC.parseVCPReply(reply, code: code) {
                useLegacyReadChecksum = legacy
                return value
            }
            usleep(20_000)
        }
        return nil
    }

    private func send(_ packet: inout [UInt8]) -> Bool {
        let status = packet.withUnsafeMutableBytes { buffer in
            IOAVServiceWriteI2C(service, DDC.chipAddress, UInt32(DDC.hostAddress),
                                buffer.baseAddress!, UInt32(buffer.count))
        }
        return status == kIOReturnSuccess
    }
}
