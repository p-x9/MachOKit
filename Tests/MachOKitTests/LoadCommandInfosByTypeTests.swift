//
//  LoadCommandInfosByTypeTests.swift
//  MachOKit
//
//

import XCTest
@_spi(Support) @testable import MachOKit

final class LoadCommandInfosByTypeTests: XCTestCase {
    /// A 64-bit Mach-O with `__PAGEZERO`, a dylib command, `__TEXT` and `__DATA`.
    private func makeMachOFile() throws -> MachOFile {
        var commands: [UInt8] = []
        func append<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { commands.append(contentsOf: $0) }
        }
        func appendSegment(_ name: String, vmaddr: UInt64, vmsize: UInt64, fileoff: UInt64) {
            append(UInt32(LC_SEGMENT_64))
            append(UInt32(MemoryLayout<segment_command_64>.size))
            commands += Array(name.utf8) + [UInt8](repeating: 0, count: 16 - name.utf8.count)
            append(vmaddr)
            append(vmsize)
            append(fileoff)
            append(vmsize) // filesize
            append(Int32(7)) // maxprot
            append(Int32(5)) // initprot
            append(UInt32(0)) // nsects
            append(UInt32(0)) // flags
        }
        appendSegment("__PAGEZERO", vmaddr: 0, vmsize: 0x1_0000_0000, fileoff: 0)
        let path = Array("/usr/lib/libA.dylib".utf8) + [UInt8](repeating: 0, count: 5)
        append(UInt32(LC_LOAD_DYLIB))
        append(UInt32(MemoryLayout<dylib_command>.size + path.count))
        append(UInt32(MemoryLayout<dylib_command>.size)) // name offset
        append(UInt32(0)) // timestamp
        append(UInt32(0x10000)) // current_version
        append(UInt32(0x10000)) // compatibility_version
        commands += path
        appendSegment("__TEXT", vmaddr: 0x1_0000_0000, vmsize: 0x4000, fileoff: 0)
        appendSegment("__DATA", vmaddr: 0x1_0000_4000, vmsize: 0x4000, fileoff: 0x8000)

        var header = mach_header_64()
        header.magic = MH_MAGIC_64
        header.cputype = CPU_TYPE_ARM64
        header.filetype = UInt32(MH_EXECUTE)
        header.ncmds = 4
        header.sizeofcmds = UInt32(commands.count)
        return try MachOFile(data: Data(withUnsafeBytes(of: header) { Array($0) } + commands))
    }

    func testSegmentsMatchDecodingInfos() throws {
        let machO = try makeMachOFile()
        let decoded = Array(machO.loadCommands.infos(of: LoadCommand.segment64))

        XCTAssertEqual(decoded.map(\.segmentName), ["__PAGEZERO", "__TEXT", "__DATA"])
        XCTAssertEqual(Array(machO.segments64).map(\.offset), decoded.map(\.offset))
        XCTAssertEqual(machO.segments.map(\.segmentName), decoded.map(\.segmentName))
        XCTAssertEqual(machO.preferredLoadAddress, 0x1_0000_0000)
        XCTAssertTrue(Array(machO.loadCommands.infos(.segment64, as: SegmentCommand.self)).isEmpty)
    }

    func testSegmentedRebaseWithOutOfRangeSegmentIndexReturnsNil() throws {
        let machO = try makeMachOFile()
        func pointer(segmentIndex: UInt64) -> DyldChainedFixupPointer {
            .init(offset: 0, fixupInfo: .arm64e_segmented(.init(rawValue: segmentIndex << 28 | 0x10)))
        }
        XCTAssertEqual(pointer(segmentIndex: 2).rebaseTargetRuntimeOffset(for: machO), 0x4010)
        // Only 3 segments exist; this used to trap.
        XCTAssertNil(pointer(segmentIndex: 15).rebaseTargetRuntimeOffset(for: machO))
    }
}
