import Foundation

/// MCCS / DDC-CI packet framing.
///
/// Host -> display: `[0x80 | length, opcode, ...payload, checksum]`, written to I2C chip 0x37
/// at data address 0x51 (the host's source address). The checksum is the XOR of the
/// destination address (0x6E), the source address (0x51) and every byte of the packet.
enum DDC {
    static let chipAddress: UInt32 = 0x37
    static let hostAddress: UInt8 = 0x51
    static let displayAddress: UInt8 = 0x6E
    /// Replies are checksummed with the virtual host address 0x50.
    static let replyChecksumSeed: UInt8 = 0x50

    enum VCP: UInt8 {
        case brightness = 0x10
    }

    private enum Opcode: UInt8 {
        case getVCP = 0x01
        case getVCPReply = 0x02
        case setVCP = 0x03
    }

    static func setVCP(_ code: VCP, value: UInt16) -> [UInt8] {
        frame([Opcode.setVCP.rawValue, code.rawValue, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    /// `legacyChecksum` omits the source address from the checksum. A few scalers only answer
    /// reads framed that way, so the reader falls back to it and remembers what worked.
    static func getVCP(_ code: VCP, legacyChecksum: Bool = false) -> [UInt8] {
        frame([Opcode.getVCP.rawValue, code.rawValue], legacyChecksum: legacyChecksum)
    }

    static func frame(_ body: [UInt8], legacyChecksum: Bool = false) -> [UInt8] {
        var packet: [UInt8] = [0x80 | UInt8(body.count)] + body
        var checksum = legacyChecksum ? displayAddress : displayAddress ^ hostAddress
        for byte in packet { checksum ^= byte }
        packet.append(checksum)
        return packet
    }

    struct VCPValue: Equatable {
        let current: UInt16
        let maximum: UInt16
    }

    static let replyLength = 11

    /// Reply layout: `[0x6E, 0x88, 0x02, result, vcp, type, maxHi, maxLo, curHi, curLo, checksum]`.
    static func parseVCPReply(_ bytes: [UInt8], code: VCP) -> VCPValue? {
        guard bytes.count >= replyLength,
              bytes[2] == Opcode.getVCPReply.rawValue,
              bytes[3] == 0x00, // 0 = no error
              bytes[4] == code.rawValue
        else { return nil }

        let maximum = UInt16(bytes[6]) << 8 | UInt16(bytes[7])
        let current = UInt16(bytes[8]) << 8 | UInt16(bytes[9])
        guard maximum > 0, current <= maximum else { return nil }

        // The reply checksum (0x50 ^ bytes[0..<10]) is deliberately not enforced: many scalers
        // send a wrong one alongside correct data, and the structural checks above already
        // reject garbage.
        return VCPValue(current: current, maximum: maximum)
    }
}
