import Foundation

/// Read-only Ninebot 5A A5 register frame helpers.
///
/// Protocol frame (before Encryption2 sealing):
///   5A A5 [payload length] 3E [board] [cmd] [reg] [args...]
/// Read request uses cmd 0x01 and one argument byte: requested read length.
/// Read reply from the vehicle uses cmd 0x04 and returns little-endian bytes.
public enum RegisterScan {
    public static func readFrame(board: UInt8, reg: UInt8, length: UInt8 = 2) -> [UInt8] {
        [0x5A, 0xA5, 0x01, 0x3E, board, 0x01, reg, length]
    }

    public static func parseReply(_ plain: [UInt8], board: UInt8, reg: UInt8) -> UInt16? {
        guard plain.count >= 8,
              plain[0] == 0x5A, plain[1] == 0xA5,
              plain[3] == board,
              plain[4] == 0x3E,
              plain[5] == 0x04,
              plain[6] == reg else { return nil }
        var value = UInt16(plain[7])
        if plain.count > 8 {
            value |= UInt16(plain[8]) << 8
        }
        return value
    }
}