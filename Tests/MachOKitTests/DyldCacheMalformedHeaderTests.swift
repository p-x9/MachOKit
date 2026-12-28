import XCTest
import MachOKit
import MachOKitC

/// The offsets, counts and sizes in a dyld cache header come from the file, so
/// a truncated or corrupted cache must make the accessors fail, not trap.
final class DyldCacheMalformedHeaderTests: XCTestCase {
    private let fileSize = 0x3000
    private let tableOffset = 0x2000

    func testInitThrowsWhenFileIsShorterThanHeader() throws {
        let data = Data("dyld_v1  x86_64".utf8) + Data([0])
        XCTAssertEqual(data.count, 16)

        try withCacheFile(data) { url in
            XCTAssertThrowsError(try DyldCache(url: url))
            XCTAssertThrowsError(try FullDyldCache(url: url))
        }
    }

    func testImageInfosAreNilWhenTheyRunPastTheEndOfTheFile() throws {
        let fits = try makeCache {
            $0.imagesOffset = UInt32(self.tableOffset)
            $0.imagesCount = 2
        }
        try withCacheFile(fits) { url in
            let cache = try DyldCache(url: url)
            XCTAssertEqual(cache.imageInfos?.count, 2)
        }

        let tooMany = try makeCache {
            $0.imagesOffset = UInt32(self.tableOffset)
            $0.imagesCount = 0xFFFF_FFFF
        }
        try withCacheFile(tooMany) { url in
            XCTAssertNil(try DyldCache(url: url).imageInfos)
        }

        let startsPastEnd = try makeCache {
            $0.imagesOffset = UInt32(self.fileSize)
            $0.imagesCount = 1
        }
        try withCacheFile(startsPastEnd) { url in
            XCTAssertNil(try DyldCache(url: url).imageInfos)
        }
    }

    func testImageTextInfosAreNilWhenTheyRunPastTheEndOfTheFile() throws {
        let fits = try makeCache {
            $0.imagesTextOffset = UInt64(self.tableOffset)
            $0.imagesTextCount = 1
        }
        try withCacheFile(fits) { url in
            let cache = try DyldCache(url: url)
            XCTAssertEqual(cache.imageTextInfos?.count, 1)
        }

        // `count * size` overflows
        let hugeCount = try makeCache {
            $0.imagesTextOffset = UInt64(self.tableOffset)
            $0.imagesTextCount = UInt64.max / 2
        }
        try withCacheFile(hugeCount) { url in
            XCTAssertNil(try DyldCache(url: url).imageTextInfos)
        }

        // `offset + length` overflows
        let hugeOffset = try makeCache {
            $0.imagesTextOffset = UInt64.max
            $0.imagesTextCount = 1
        }
        try withCacheFile(hugeOffset) { url in
            XCTAssertNil(try DyldCache(url: url).imageTextInfos)
        }
    }

    func testCodeSignIsNilWhenSignatureRunsPastTheEndOfTheFile() throws {
        let fits = try makeCache {
            $0.codeSignatureOffset = 0x2800
            $0.codeSignatureSize = 0x100
        }
        try withCacheFile(fits) { url in
            XCTAssertNotNil(try DyldCache(url: url).codeSign)
        }

        let cases: [(offset: UInt64, size: UInt64)] = [
            (0x2800, 0x1000),
            (0x2800, UInt64.max),
            (UInt64.max, 1),
            (UInt64(fileSize) + 1, 0),
        ]
        for (offset, size) in cases {
            let data = try makeCache {
                $0.codeSignatureOffset = offset
                $0.codeSignatureSize = size
            }
            try withCacheFile(data) { url in
                XCTAssertNil(
                    try DyldCache(url: url).codeSign,
                    "offset: \(offset), size: \(size)"
                )
            }
        }
    }

    private func makeCache(
        configureHeader: (inout dyld_cache_header) -> Void
    ) throws -> Data {
        var header = dyld_cache_header()
        // The header of a macOS 26 cache: everything up to `cputype`.
        let headerSize = try XCTUnwrap(
            MemoryLayout<dyld_cache_header>.offset(of: \.cputype)
        )
        withUnsafeMutableBytes(of: &header.magic) {
            $0.copyBytes(from: "dyld_v1  x86_64".utf8)
        }
        header.mappingOffset = UInt32(headerSize)
        configureHeader(&header)

        var data = Data(repeating: 0, count: fileSize)
        withUnsafeBytes(of: header) { bytes in
            data.replaceSubrange(0..<headerSize, with: bytes.prefix(headerSize))
        }
        return data
    }

    private func withCacheFile(_ data: Data, _ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }
}
