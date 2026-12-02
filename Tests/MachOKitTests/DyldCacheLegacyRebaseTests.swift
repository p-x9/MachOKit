import XCTest
import MachOKit
import MachOKitC

final class DyldCacheLegacyRebaseTests: XCTestCase {
    private let dataOffset = 0x1000
    private let slideInfoOffset = 0x2000

    func testV1ReturnsFullUnslidPointerFromDataMapping() throws {
        let base: UInt64 = 0x7FFF_8000_0000
        let target = base + 0x800
        var slideInfo = dyld_cache_slide_info()
        slideInfo.version = 1
        slideInfo.toc_offset = UInt32(MemoryLayout.size(ofValue: slideInfo))
        slideInfo.toc_count = 1
        slideInfo.entries_offset = 0x80
        slideInfo.entries_count = 1
        slideInfo.entries_size = 0x80
        var data = try makeCache(
            magic: "dyld_v1  x86_64",
            base: base,
            slideInfoSize: 0x100
        )
        write(slideInfo, to: &data, at: slideInfoOffset)
        data[slideInfoOffset + Int(slideInfo.entries_offset)] = 1
        write(target, to: &data, at: dataOffset)
        write(target, to: &data, at: 0x800)

        try withCacheFile(data) { url in
            let cache = try DyldCache(url: url)
            XCTAssertNil(cache.expectedCacheFileSize)
            let mappings = try XCTUnwrap(cache.mappingAndSlideInfos)
            XCTAssertEqual(mappings.map(\.fileOffset), [0, UInt64(dataOffset), UInt64(slideInfoOffset)])
            XCTAssertEqual(mappings.map(\.slideInfoFileOffset), [0, UInt64(slideInfoOffset), 0])
            let mapping = try XCTUnwrap(cache.mappingAndSlideInfo(forFileOffset: UInt64(dataOffset)))
            XCTAssertEqual(mapping.slideInfoFileSize, 0x100)
            XCTAssertEqual(mapping.slideInfoVersion(in: cache), .v1)
            XCTAssertEqual(mapping.slideInfo(in: cache)?.version, .v1)
            XCTAssertEqual(cache.resolveRebase(at: UInt64(dataOffset)), target)
            XCTAssertEqual(cache.resolveRebase(at: 0x800), target)
            XCTAssertEqual(cache.resolveOptionalRebase(at: 0x800), target)
            XCTAssertEqual(cache.resolveRebase(at: 0x808), 0)
            XCTAssertNil(cache.resolveOptionalRebase(at: 0x808))
            XCTAssertNil(cache.resolveRebase(at: UInt64(slideInfoOffset - 4)))
            XCTAssertNil(cache.resolveRebase(at: 0x3000))
        }
    }

    func testV2Decodes32BitChainUsingHeaderMaskAndValueAdd() throws {
        let base: UInt64 = 0x2000_0000
        let slideInfo = makeSlideInfoV2(base: base)
        var data = try makeCache(
            magic: "dyld_v1  armv7s",
            base: base,
            slideInfoSize: slideInfo.page_extras_offset
        )
        write(slideInfo, to: &data, at: slideInfoOffset)
        // The first chain entry points 12 bytes forward to an encoded null.
        write(UInt32(0x6000_1234), to: &data, at: dataOffset)
        let nullOffset = dataOffset + 12
        write(UInt32(0x2000_0000), to: &data, at: nullOffset)

        try withCacheFile(data) { url in
            let cache = try FullDyldCache(url: url)
            let mapping = try XCTUnwrap(cache.mappingAndSlideInfo(forFileOffset: UInt64(dataOffset)))
            XCTAssertEqual(mapping.slideInfo(in: cache)?.version, .v2)
            XCTAssertEqual(cache.resolveRebase(at: UInt64(dataOffset)), base + 0x1234)
            XCTAssertEqual(cache.resolveRebase(at: UInt64(nullOffset)), 0)
            XCTAssertNil(cache.resolveOptionalRebase(at: UInt64(nullOffset)))
        }
    }

    func testV4ResolvesPointersAndRejectsNonPointerChainEntries() throws {
        let base: UInt64 = 0x2000_0000
        var slideInfo = dyld_cache_slide_info4()
        slideInfo.version = 4
        slideInfo.page_size = 0x1000
        slideInfo.page_starts_offset = UInt32(MemoryLayout.size(ofValue: slideInfo))
        slideInfo.page_starts_count = 1
        slideInfo.page_extras_offset = slideInfo.page_starts_offset + 2
        slideInfo.delta_mask = 0xC000_0000
        slideInfo.value_add = base
        var data = try makeCache(
            magic: "dyld_v1arm64_32",
            base: base,
            slideInfoSize: slideInfo.page_extras_offset
        )
        write(slideInfo, to: &data, at: slideInfoOffset)
        // The chain contains a pointer, a null, 42, and -1.
        write(UInt32(0x4000_8000), to: &data, at: dataOffset)
        write(UInt32(0x4000_0000), to: &data, at: dataOffset + 4)
        write(UInt32(0x4000_002A), to: &data, at: dataOffset + 8)
        write(UInt32(0x3FFF_FFFF), to: &data, at: dataOffset + 12)

        try withCacheFile(data) { url in
            let cache = try DyldCache(url: url)
            XCTAssertEqual(cache.resolveRebase(at: UInt64(dataOffset)), base + 0x8000)
            XCTAssertEqual(cache.resolveRebase(at: UInt64(dataOffset + 4)), 0)
            XCTAssertNil(cache.resolveOptionalRebase(at: UInt64(dataOffset + 4)))
            for offset in [dataOffset + 8, dataOffset + 12] {
                XCTAssertNil(cache.resolveRebase(at: UInt64(offset)))
                XCTAssertNil(cache.resolveOptionalRebase(at: UInt64(offset)))
            }
        }
    }

    func testCFStringResolvesRawPointerAndEncodedNullThroughCache() throws {
        let base: UInt64 = 0x2000_0000
        let machOOffset = 0x800
        let stringOffset = 0x900
        var machHeader = mach_header()
        machHeader.magic = MH_MAGIC
        machHeader.cputype = CPU_TYPE_ARM
        machHeader.cpusubtype = CPU_SUBTYPE_ARM_V7S
        machHeader.filetype = UInt32(MH_DYLIB)
        let slideInfo = makeSlideInfoV2(base: base)

        for hasSlideInfo in [false, true] {
            var data = try makeCache(
                magic: "dyld_v1  armv7s",
                base: base,
                slideInfoSize: hasSlideInfo ? slideInfo.page_extras_offset : 0
            )
            write(machHeader, to: &data, at: machOOffset)
            data.replaceSubrange(stringOffset..<(stringOffset + 4), with: "test".utf8)
            var layout = CFString32.Layout()
            layout._base._cfinfo.0 = 0xC8
            layout._length = 4
            // In the chain, the delta-only value is null. As a raw pointer,
            // it would point to the cache magic and yield "dyld".
            layout._ptr = hasSlideInfo ? UInt32(base) : UInt32(base + UInt64(stringOffset))
            let record = CFString32(layout: layout, address: base + UInt64(dataOffset))
            write(layout, to: &data, at: dataOffset)
            if hasSlideInfo {
                write(slideInfo, to: &data, at: slideInfoOffset)
                let pageStart = UInt16(record._stringPointerOffset / 4)
                write(pageStart, to: &data, at: slideInfoOffset + Int(slideInfo.page_starts_offset))
            }

            try withCacheFile(data) { url in
                let cache = try DyldCache(url: url)
                let image = try MachOFile(url: url, imagePath: "/fixture.dylib", headerStartOffsetInCache: machOOffset, cache: cache)
                XCTAssertEqual(record.string(in: image), hasSlideInfo ? nil : "test")
            }
        }
    }

    private func makeSlideInfoV2(base: UInt64) -> dyld_cache_slide_info2 {
        var slideInfo = dyld_cache_slide_info2()
        slideInfo.version = 2
        slideInfo.page_size = 0x1000
        slideInfo.page_starts_offset = UInt32(MemoryLayout.size(ofValue: slideInfo))
        slideInfo.page_starts_count = 1
        slideInfo.page_extras_offset = slideInfo.page_starts_offset + 2
        slideInfo.delta_mask = 0xE000_0000
        slideInfo.value_add = base
        return slideInfo
    }

    func testExpectedLegacyCacheFileSizeIncludesUnmappedLocalSymbols() throws {
        let signatureOffset: UInt64 = 0x4000
        let signatureSize: UInt64 = 0x200
        let expectedSize = Int(signatureOffset + signatureSize)
        var data = try makeCache(magic: "dyld_v1  x86_64", base: 0x7FFF_8000_0000, slideInfoSize: 0) {
            $0.localSymbolsOffset = 0x3000
            $0.localSymbolsSize = 0x1000
            $0.codeSignatureOffset = signatureOffset
            $0.codeSignatureSize = signatureSize
        }
        data.count = expectedSize

        try withCacheFile(data) { url in
            XCTAssertEqual(try DyldCache(url: url).expectedCacheFileSize, expectedSize)
            XCTAssertEqual(try FullDyldCache(url: url).expectedCacheFileSize, expectedSize)
        }
    }

    private func makeCache(
        magic: String,
        base: UInt64,
        slideInfoSize: UInt32,
        configureHeader: (inout dyld_cache_header) -> Void = { _ in }
    ) throws -> Data {
        var header = dyld_cache_header()
        let mappingOffset = try XCTUnwrap(
            MemoryLayout<dyld_cache_header>.offset(of: \.imagesTextCount)
        ) + MemoryLayout<UInt64>.size
        withUnsafeMutableBytes(of: &header.magic) { $0.copyBytes(from: magic.utf8) }
        header.mappingOffset = UInt32(mappingOffset)
        header.mappingCount = 3
        header.slideInfoOffsetUnused = slideInfoSize == 0 ? 0 : UInt64(slideInfoOffset)
        header.slideInfoSizeUnused = UInt64(slideInfoSize)
        configureHeader(&header)

        var data = Data(repeating: 0, count: 0x3000)
        withUnsafeBytes(of: header) { bytes in
            data.replaceSubrange(0..<mappingOffset, with: bytes.prefix(mappingOffset))
        }
        for index in 0..<3 {
            var mapping = dyld_cache_mapping_info()
            mapping.fileOffset = UInt64(index * 0x1000)
            mapping.address = base + mapping.fileOffset
            mapping.size = 0x1000
            let offset = mappingOffset + index * MemoryLayout<dyld_cache_mapping_info>.stride
            write(mapping, to: &data, at: offset)
        }
        return data
    }

    private func write<T>(_ value: T, to data: inout Data, at offset: Int) {
        withUnsafeBytes(of: value) { bytes in
            data.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
        }
    }

    private func withCacheFile(_ data: Data, _ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }
}
