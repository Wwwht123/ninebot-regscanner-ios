import XCTest
@testable import RideCurrentCore

final class RegisterScanTests: XCTestCase {
    func testReadFrameUsesOneByteRegisterAndLength() {
        XCTAssertEqual(
            RegisterScan.readFrame(board: 0x01, reg: 0xA6, length: 2),
            Hex.decode("5AA5013E0101A602")
        )
        XCTAssertEqual(
            RegisterScan.readFrame(board: 0x20, reg: 0x05, length: 2),
            Hex.decode("5AA5013E20010502")
        )
    }

    func testParseReply() {
        let reply = Hex.decode("5AA502013E04A63412")
        XCTAssertEqual(RegisterScan.parseReply(reply, board: 0x01, reg: 0xA6), 0x1234)
        XCTAssertNil(RegisterScan.parseReply(reply, board: 0x01, reg: 0xA7))
        XCTAssertNil(RegisterScan.parseReply(Hex.decode("5AA501013E04A600"), board: 0x01, reg: 0xA6))
    }

    func testOneByteReply() {
        let reply = Hex.decode("5AA501013E04A67F")
        XCTAssertEqual(RegisterScan.parseReply(reply, board: 0x01, reg: 0xA6), 0x7F)
    }
}