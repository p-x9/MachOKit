import XCTest
@testable import MachOKit

final class SegmentCommandRangeTests: XCTestCase {
    func testSegmentRangesPreserveFullWidth() {
        var layout = segment_command_64()
        layout.fileoff = UInt64.max - 0x2000
        layout.filesize = 0x100
        layout.vmaddr = UInt64.max - 0x1000
        layout.vmsize = 0x200
        let segment: any SegmentCommandProtocol = SegmentCommand64(layout, offset: 0)
        XCTAssertEqual(segment.fileRange, layout.fileoff..<(layout.fileoff + 0x100))
        XCTAssertEqual(segment.fileBackedVirtualMemoryRange, layout.vmaddr..<(layout.vmaddr + 0x100))
        XCTAssertEqual(segment.virtualMemoryRange, layout.vmaddr..<(layout.vmaddr + 0x200))

        layout.filesize = 0x2001
        let overflowing: any SegmentCommandProtocol = SegmentCommand64(layout, offset: 0)
        XCTAssertNil(overflowing.fileRange)
        XCTAssertNil(overflowing.fileBackedVirtualMemoryRange)
    }
}
