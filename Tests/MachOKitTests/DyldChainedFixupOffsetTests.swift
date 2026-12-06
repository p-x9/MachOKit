import XCTest
@_spi(Support) @testable import MachOKit

final class DyldChainedFixupOffsetTests: XCTestCase {
    private let headerOffset = 0x4000

    func testReadsFileBytesAndLooksUpVMOffsets() throws {
        let machO = try MachOFile(data: fixture(), headerStartOffset: headerOffset)
        let fixups = try XCTUnwrap(machO.dyldChainedFixups)
        let segment = try XCTUnwrap(fixups.startsInSegments(of: fixups.startsInImage).first { $0.page_count > 0 })

        XCTAssertEqual(fixups.pointers(of: segment, in: machO).map(\.offset), [0x3010, 0x3018, 0x3020, 0x3028])
        XCTAssertEqual(fixups.pointer(for: 0x3010, in: machO)?.fixupInfo.rebase?.target, 0x3080)
        XCTAssertEqual(fixups.pointer(forUnslidAddress: 0x100003010, in: machO)?.offset, 0x3010)
        XCTAssertNil(fixups.pointer(forUnslidAddress: 0x3010, in: machO)) // Below the preferred load address.
        XCTAssertEqual(fixups.pointer(forFileOffset: 0x1010, in: machO)?.offset, 0x3010)
        XCTAssertNil(fixups.pointer(for: 0x4020, in: machO)) // Zero-fill page.

        XCTAssertEqual(machO.resolveRebase(at: 0x1010), 0x3080)
        XCTAssertNil(machO.resolveRebase(at: 0x3010)) // VM offset passed as a file offset.
        XCTAssertEqual(machO.resolveOptionalRebase(at: 0x1010), 0x3080)
        XCTAssertEqual(machO.resolveRebase(at: 0x1028), 0)
        XCTAssertNil(machO.resolveOptionalRebase(at: 0x1028))
        XCTAssertEqual(machO.resolveBind(at: 0x1018)?.addend, 3)
        XCTAssertNil(machO.resolveBind(at: 0x1020)) // Import ordinal out of range.

        let stub = Stub(rawData: Data(), address: 0x100000200, indirectSymbolIndex: nil, branch: .unknown)
        let objcStub = ObjCStub(stub: stub, selectorReference: 0x100003010)
        XCTAssertEqual(objcStub.selector(in: machO), "selector")
    }

    func testUnslidAddressRejectsInconsistentSegmentOffset() throws {
        let machO = try MachOFile(data: fixture(segmentOffset: 0x5000), headerStartOffset: headerOffset)
        let fixups = try XCTUnwrap(machO.dyldChainedFixups)
        XCTAssertNil(fixups.pointer(forUnslidAddress: 0x100003010, in: machO))
    }

    func testCacheBindUsesTheOwningFileOffset() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fixture(inCache: true).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = try DyldCache(url: url)
        let image = try MachOFile(url: url, headerStartOffsetInCache: headerOffset, cache: cache)
        XCTAssertEqual(image.resolveBind(at: 0x9018)?.addend, 3)
        let fixups = try XCTUnwrap(image.dyldChainedFixups)
        XCTAssertNil(fixups.pointer(for: 0x3020, in: image)) // Slot exists on disk, just outside the mapping.
    }

    private func fixture(inCache: Bool = false, segmentOffset: UInt64 = 0x3000) -> Data {
        let baseVMAddress: UInt64 = 0x100000000
        // Load command file offsets use the Mach-O header or the cache file as their origin.
        let fileOrigin = inCache ? 0 : headerOffset
        let dataOffset = inCache ? 0x9000 : 0x5000
        let payloadOffset = 0x8000
        let payloadSize = 78
        var data = Data(count: 0xA000)

        func store<T>(_ value: T, at offset: Int) {
            withUnsafeBytes(of: value) {
                data.replaceSubrange(offset ..< offset + $0.count, with: $0)
            }
        }

        if inCache {
            var header = dyld_cache_header()
            withUnsafeMutableBytes(of: &header.magic) { $0.copyBytes(from: "dyld_v1   arm64".utf8) }
            header.mappingOffset = 0x300
            header.mappingCount = 1
            header.cputype = CPU_TYPE_ARM64
            header.cpusubtype = CPU_SUBTYPE_ARM64_ALL
            store(header, at: 0)
            var mapping = dyld_cache_mapping_info()
            mapping.address = baseVMAddress + 0x3000
            mapping.fileOffset = UInt64(dataOffset)
            mapping.size = 0x20
            store(mapping, at: Int(header.mappingOffset))
        }

        let segmentCommandSize = MemoryLayout<segment_command_64>.size
        func storeSegment(
            _ name: String,
            vmOffset: UInt64,
            vmSize: UInt64,
            offsetInFile: Int,
            fileSize: UInt64,
            index: Int
        ) {
            var command = segment_command_64()
            command.cmd = UInt32(LC_SEGMENT_64)
            command.cmdsize = UInt32(segmentCommandSize)
            command.vmaddr = baseVMAddress + vmOffset
            command.vmsize = vmSize
            command.fileoff = UInt64(offsetInFile - fileOrigin)
            command.filesize = fileSize
            withUnsafeMutableBytes(of: &command.segname) { $0.copyBytes(from: name.utf8) }
            store(command, at: headerOffset + MemoryLayout<mach_header_64>.size + index * segmentCommandSize)
        }

        var header = mach_header_64()
        header.magic = UInt32(MH_MAGIC_64)
        header.cputype = CPU_TYPE_ARM64
        header.filetype = UInt32(MH_DYLIB)
        header.ncmds = 4
        header.sizeofcmds = UInt32(3 * segmentCommandSize + MemoryLayout<linkedit_data_command>.size)
        store(header, at: headerOffset)
        storeSegment("__TEXT", vmOffset: 0, vmSize: 0x1000, offsetInFile: headerOffset, fileSize: 0x1000, index: 0)
        storeSegment("__DATA", vmOffset: 0x3000, vmSize: 0x2000, offsetInFile: dataOffset, fileSize: 0x1000, index: 1)
        storeSegment("__LINKEDIT", vmOffset: 0x5000, vmSize: 0x1000, offsetInFile: payloadOffset, fileSize: UInt64(payloadSize), index: 2)

        var command = linkedit_data_command()
        command.cmd = UInt32(LC_DYLD_CHAINED_FIXUPS)
        command.cmdsize = UInt32(MemoryLayout<linkedit_data_command>.size)
        command.dataoff = UInt32(payloadOffset - fileOrigin)
        command.datasize = UInt32(payloadSize)
        store(command, at: headerOffset + MemoryLayout<mach_header_64>.size + 3 * segmentCommandSize)

        var fixups = DyldChainedFixupsHeader.Layout()
        fixups.starts_offset = 28
        fixups.imports_offset = 72
        fixups.symbols_offset = 76
        fixups.imports_count = 1
        fixups.imports_format = UInt32(DYLD_CHAINED_IMPORT)
        store(fixups, at: payloadOffset)
        store(UInt32(3), at: payloadOffset + 28) // seg_count
        store(UInt32(16), at: payloadOffset + 36) // seg_info_offset[1]

        var starts = DyldChainedStartsInSegment.Layout()
        starts.size = 26
        starts.page_size = 0x1000
        starts.pointer_format = UInt16(DYLD_CHAINED_PTR_64_OFFSET)
        starts.segment_offset = segmentOffset
        starts.page_count = 2
        starts.page_start = 0x10
        store(starts, at: payloadOffset + 44)
        store(UInt16(0x20), at: payloadOffset + 68) // page_start[1]

        // Import 0 names "s". The ObjC selector string is the rebase target.
        store(UInt8(ascii: "s"), at: payloadOffset + 76)
        data.replaceSubrange(dataOffset + 0x80 ..< dataOffset + 0x89, with: "selector\0".utf8)

        let next = UInt64(2) << 51 // Two strides of four bytes.
        let bind = UInt64(1) << 63
        store(next | 0x3080, at: dataOffset + 0x10)
        store(bind | next | UInt64(3) << 24, at: dataOffset + 0x18)
        store(bind | next | 1, at: dataOffset + 0x20)
        // The last slot (+0x28) is zero. Reading its VM offset as a file offset would find nonzero bytes.
        store(UInt64(0x600), at: headerOffset + 0x3028)
        return data
    }
}
