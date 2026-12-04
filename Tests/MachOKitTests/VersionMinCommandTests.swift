import XCTest
import MachOKit

final class VersionMinCommandTests: XCTestCase {
    func testMinimumOSVersionAndSDKUseSeparateFields() {
        var layout = VersionMinCommand.Layout()
        layout.cmd = UInt32(LC_VERSION_MIN_MACOSX)
        layout.cmdsize = UInt32(MemoryLayout<VersionMinCommand.Layout>.size)
        layout.version = 0x000A_0F07
        layout.sdk = 0x000E_0201

        let command = VersionMinCommand(layout, offset: 0)
        XCTAssertEqual(command.version, Version(major: 10, minor: 15, patch: 7))
        XCTAssertEqual(command.sdk, Version(major: 14, minor: 2, patch: 1))
    }
}
