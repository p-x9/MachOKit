import XCTest
import FileIO
@_spi(Support) @testable import MachOKit
import MachOKitC

final class FullDyldCacheLocateValueTests: XCTestCase {
    private let cacheBase: UInt64 = 0x180000000
    private let cacheSpacing: UInt64 = 0x4000

    private func withCache(_ body: (FullDyldCache, URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("dyld_shared_cache_arm64e")
        let uuids = (0..<3).map { _ in UUID() }
        for index in 0..<3 {
            var header = dyld_cache_header()
            withUnsafeMutableBytes(of: &header.magic) { bytes in
                for (i, byte) in "dyld_v1  arm64e".utf8.enumerated() { bytes[i] = byte }
            }
            header.mappingOffset = 0x238
            header.mappingCount = 1
            header.cputype = CPU_TYPE_ARM64
            header.cpusubtype = CPU_SUBTYPE_ARM64E
            header.sharedRegionStart = cacheBase
            header.uuid = uuids[index].uuid
            header.mappingWithSlideOffset = 0x258
            header.mappingWithSlideCount = 1
            header.codeSignatureOffset = UInt64(0x3000 + index * 0x1000)
            header.codeSignatureSize = 0x1000
            if index == 0 {
                header.subCacheArrayOffset = 0x400
                header.subCacheArrayCount = 2
            }
            var data = Data(repeating: 0, count: Int(header.codeSignatureOffset + header.codeSignatureSize))
            withUnsafeBytes(of: &header) { data.replaceSubrange(0..<$0.count, with: $0) }
            var mapping = dyld_cache_mapping_info()
            mapping.address = cacheBase + UInt64(index) * cacheSpacing
            mapping.fileOffset = 0x1000
            mapping.size = 0x10
            let mappingOffset = Int(header.mappingOffset)
            withUnsafeBytes(of: &mapping) {
                data.replaceSubrange(mappingOffset ..< mappingOffset + $0.count, with: $0)
            }
            data[0x100E] = UInt8(index)
            data[0x100F] = 0xAA
            var slideMapping = dyld_cache_mapping_and_slide_info()
            slideMapping.address = mapping.address
            slideMapping.fileOffset = mapping.fileOffset
            slideMapping.size = mapping.size
            let slideMappingOffset = Int(header.mappingWithSlideOffset)
            withUnsafeBytes(of: &slideMapping) {
                data.replaceSubrange(slideMappingOffset..<(slideMappingOffset + $0.count), with: $0)
            }
            if index == 0 {
                for subIndex in 1...2 {
                    var entry = dyld_subcache_entry()
                    entry.uuid = uuids[subIndex].uuid
                    withUnsafeMutableBytes(of: &entry.fileSuffix) { bytes in
                        for (i, byte) in String(format: ".%02d", subIndex).utf8.enumerated() { bytes[i] = byte }
                    }
                    let offset = 0x400 + (subIndex - 1) * MemoryLayout<dyld_subcache_entry>.size
                    withUnsafeBytes(of: &entry) { data.replaceSubrange(offset..<(offset + $0.count), with: $0) }
                }
            }
            let path = index == 0 ? url : URL(fileURLWithPath: url.path + String(format: ".%02d", index))
            try data.write(to: path)
        }
        try body(FullDyldCache(url: url), directory)
    }

    func testFileSliceUsesTheMappedSubcacheAndStopsAtTheMappingEnd() throws {
        try withCache { full, _ in
            let receiver = full.subCaches[0]
            let address = cacheBase + 2 * cacheSpacing + 0xE
            let slice = try XCTUnwrap(receiver.fileSlice(atUnslidAddress: address, maximumLength: 8))
            XCTAssertEqual(try slice.readAllData(), Data([2, 0xAA]))
            XCTAssertEqual(try receiver.fileSlice(atUnslidAddress: address, maximumLength: 1)?.size, 1)
        }
    }

    func testExpectedCacheFileSizeUsesEachFileHeader() throws {
        try withCache { full, _ in
            XCTAssertEqual(full.expectedCacheFileSize, 0x4000)
            XCTAssertEqual(full.allCaches.map(\.expectedCacheFileSize), [0x4000, 0x5000, 0x6000])
        }
    }

    func testReceiverFirstAndEachRemainingCacheOnceWithoutReopeningFiles() throws {
        try withCache { full, _ in
            let caches = full.allCaches
            let receiver = caches[1]
            // Already mapped files remain readable after unlinking. A path-based
            // fallback would fail, proving this uses the FullDyldCache handles.
            for url in full.urls { try FileManager.default.removeItem(at: url) }
            var visited: [UUID] = []
            let result: DyldCache.LocatedValue<Int>? = try receiver.locateValue {
                visited.append($0.header.uuid)
                return $0.header.uuid == caches[2].header.uuid ? 42 : nil
            }
            XCTAssertEqual(result?.value, 42)
            XCTAssertEqual(result?.cache.header.uuid, caches[2].header.uuid)
            XCTAssertEqual(visited, [caches[1], caches[0], caches[2]].map { $0.header.uuid })
            XCTAssertNil(full.locateValue { _ -> Int? in nil })
            XCTAssertEqual(full.locateValue(\.cpu)?.cache.header.uuid, caches[0].header.uuid)
        }
    }

    func testResolverErrorIsPropagated() throws {
        enum Failure: Error { case expected }
        try withCache { full, _ in
            let receiver = full.subCaches[0]
            var calls = 0
            XCTAssertThrowsError(try receiver.locateValue { cache -> Int? in
                calls += 1
                if cache.header.uuid == full.header.uuid { throw Failure.expected }
                return nil
            }) { XCTAssertTrue($0 is Failure) }
            XCTAssertEqual(calls, 2)
        }
    }
}
