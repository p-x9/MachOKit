import XCTest
@testable import MachOKit
import MachOKitC

final class DyldCacheBaseAddressTests: XCTestCase {
    func testAddressAtFileOffsetHandlesOverflow() throws {
        let header = makeHeader(mappingOffset: MemoryLayout<dyld_cache_header>.size)
        let data = makeCache(header: header, mappingAddress: UInt64.max - 1)
        try withCacheFile(data) { url in
            let cache = try DyldCache(url: url)
            XCTAssertEqual(cache.address(of: 1), UInt64.max)
            XCTAssertNil(cache.address(of: 2))
        }
    }

    func testLegacyCacheReadsCacheRelativeDataUsingFirstMapping() throws {
        // dyld-433's header ends after imagesTextCount. In this fixture,
        // the modern sharedRegionStart field would read the mapping's size.
        let mappingOffset = try XCTUnwrap(
            MemoryLayout<dyld_cache_header>.offset(of: \.imagesTextCount)
        ) + MemoryLayout<UInt64>.size
        let baseAddress: UInt64 = 0x1800_0000
        var header = makeHeader(mappingOffset: mappingOffset)
        header.mappingCount = 3
        var data = makeCache(header: header, mappingAddress: baseAddress)
        data.count = 0x3000
        for index in 1..<3 {
            var mapping = dyld_cache_mapping_info()
            mapping.fileOffset = UInt64(index * 0x1000)
            mapping.address = baseAddress + mapping.fileOffset
            mapping.size = 0x1000
            let offset = mappingOffset + index * MemoryLayout<dyld_cache_mapping_info>.stride
            write(mapping, to: &data, at: offset)
        }
        let tableOffset = 0x400
        write(UInt32(0x1234), to: &data, at: tableOffset)

        try withCacheFile(data) { url in
            try assertTableRead(in: DyldCache(url: url), at: tableOffset)
            try assertTableRead(in: FullDyldCache(url: url), at: tableOffset)
        }
    }

    func testSubcacheUsesMainCacheBaseForCacheRelativeReads() throws {
        let mappingOffset = MemoryLayout<dyld_cache_header>.size
        let baseAddress: UInt64 = 0x1800_0000
        let subcacheOffset = 0x4000
        let subcacheAddress = baseAddress + UInt64(subcacheOffset)
        let suffix = ".01"

        var mainHeader = makeHeader(mappingOffset: mappingOffset)
        mainHeader.sharedRegionStart = baseAddress
        mainHeader.subCacheArrayOffset = 0x400
        mainHeader.subCacheArrayCount = 1
        var subcacheHeader = makeHeader(mappingOffset: mappingOffset)
        subcacheHeader.sharedRegionStart = subcacheAddress
        var mainData = makeCache(header: mainHeader, mappingAddress: baseAddress)
        var subcacheData = makeCache(header: subcacheHeader, mappingAddress: subcacheAddress)
        var entry = dyld_subcache_entry()
        withUnsafeMutableBytes(of: &entry.fileSuffix) { bytes in
            bytes.copyBytes(from: suffix.utf8)
        }
        entry.cacheVMOffset = UInt64(subcacheOffset)
        write(entry, to: &mainData, at: Int(mainHeader.subCacheArrayOffset))

        let tableOffsetInFile = 0x400
        write(UInt32(0x1234), to: &subcacheData, at: tableOffsetInFile)
        let tableCacheOffset = subcacheOffset + tableOffsetInFile

        try withCacheFile(mainData) { url in
            let subcacheURL = URL(fileURLWithPath: url.path + suffix)
            try subcacheData.write(to: subcacheURL)

            let fullCache = try FullDyldCache(url: url)
            let subcache = try XCTUnwrap(fullCache.subCaches.first)
            try assertTableRead(in: fullCache, at: tableCacheOffset)
            try assertTableRead(in: subcache, at: tableCacheOffset)
        }

        var loadedData = mainData
        loadedData.count = subcacheOffset
        loadedData.append(subcacheData)
        try loadedData.withUnsafeBytes { bytes in
            let ptr = try XCTUnwrap(bytes.baseAddress)
            let main = try DyldCacheLoaded(ptr: ptr)
            let subcache = try DyldCacheLoaded(
                subcachePtr: ptr.advanced(by: subcacheOffset),
                mainCacheHeader: main.header
            )
            XCTAssertEqual(subcache.mainCachePtr, ptr)
        }
    }

    private func assertTableRead<Cache: _DyldCacheFileRepresentable>(
        in cache: Cache,
        at tableOffset: Int
    ) throws {
        let reader = try XCTUnwrap(_ObjCHashTableFileReader(cache: cache, tableOffset: tableOffset))
        let value: UInt32? = reader.read(at: 0)
        XCTAssertEqual(value, 0x1234)
    }

    private func makeHeader(mappingOffset: Int) -> dyld_cache_header {
        var header = dyld_cache_header()
        withUnsafeMutableBytes(of: &header.magic) { bytes in
            bytes.copyBytes(from: "dyld_v1   arm64".utf8)
        }
        header.mappingOffset = UInt32(mappingOffset)
        header.mappingCount = 1
        header.cputype = CPU_TYPE_ARM64
        header.cpusubtype = CPU_SUBTYPE_ARM64_ALL
        return header
    }

    private func makeCache(header: dyld_cache_header, mappingAddress: UInt64) -> Data {
        var data = Data(repeating: 0, count: 0x1000)
        withUnsafeBytes(of: header) { bytes in
            let headerSize = Int(header.mappingOffset)
            data.replaceSubrange(0..<headerSize, with: bytes.prefix(headerSize))
        }
        var mapping = dyld_cache_mapping_info()
        mapping.address = mappingAddress
        mapping.size = UInt64(data.count)
        write(mapping, to: &data, at: Int(header.mappingOffset))
        return data
    }

    private func write<T>(_ value: T, to data: inout Data, at offset: Int) {
        withUnsafeBytes(of: value) { bytes in
            data.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
        }
    }

    private func withCacheFile(_ data: Data, _ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("dyld_shared_cache_arm64")
        try data.write(to: url)
        try body(url)
    }
}
