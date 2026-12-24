//
//  OldObjCHashTableTests.swift
//  MachOKit
//
//  Created by p-x9 on 2026/10/21
//
//

import XCTest
@testable import MachOKit
import MachOKitC

/// Tests for hash tables of `objc_opt_t` version 12 - 15 using synthetic tables,
/// since caches with these formats are not available on recent OSes.
final class OldObjCHashTableTests: XCTestCase {
    /// offset of the synthetic table from start address of main cache
    let tableOffset = 0x1000

    func testObjCOpt15Layout() {
        XCTAssertEqual(MemoryLayout<objc_opt_t_15>.offset(of: \.protocolopt2_offset), 28)
        XCTAssertEqual(MemoryLayout<objc_stringhash_t>.size, MemoryLayout<objc_string_hash_table>.size)
    }

    func testSelectorTable() throws {
        for version in [12, 13, 15] {
            let keys = ["alloc", "init", "description"]
            let synthetic = SyntheticTable(version: version, keys: keys, values: .none)
            let table = OldObjCSelectorHashTable(
                layout: synthetic.layout,
                offset: tableOffset,
                optimizationVersion: version
            )

            try synthetic.withReader { reader in
                for key in keys {
                    let entry = try XCTUnwrap(table._selector(named: key, reader: reader), "\(key) v\(version)")
                    XCTAssertEqual(entry.name, key)
                    XCTAssertEqual(entry.offset, tableOffset + synthetic.stringOffsets[key]!)
                }
                XCTAssertNil(table._selector(named: "release", reader: reader))

                // Empty buckets are skipped (version 12 marks them with the offset of `zero`)
                let selectors = Array(table._selectors(reader: reader))
                XCTAssertEqual(Set(selectors.map(\.name)), Set(keys), "v\(version)")
            }
        }
    }

    func testClassTable() throws {
        var headerOptimizationLayout = objc_headeropt_ro_t_64()
        headerOptimizationLayout.count = 3
        headerOptimizationLayout.entsize = 16
        let headerOptimization = ObjCHeaderOptimizationRO64(
            layout: headerOptimizationLayout,
            offset: 0x800
        )
        // offset of header info at index from start of the table
        func headerInfo(_ index: Int) -> Int32 {
            Int32(headerOptimization.offset + headerOptimization.layoutSize + 16 * index - tableOffset)
        }

        for version in [12, 13, 15] {
            let values: [String: [objc_classheader_t]] = [
                "NSObject": [.init(clsOffset: 0x200, hiOffset: headerInfo(0))],
                "NSString": [
                    .init(clsOffset: 0x300, hiOffset: headerInfo(1)),
                    .init(clsOffset: 0x400, hiOffset: headerInfo(2))
                ],
                "NSArray": [.init(clsOffset: -0x500, hiOffset: headerInfo(2))]
            ]
            let synthetic = SyntheticTable(version: version, keys: Array(values.keys), values: .classes(values))
            let table = OldObjCClassHashTable(
                layout: synthetic.layout,
                offset: tableOffset,
                optimizationVersion: version
            )

            try synthetic.withReader { reader in
                for (name, headers) in values {
                    let entry = try XCTUnwrap(table._entry(named: name, reader: reader), "\(name) v\(version)")
                    XCTAssertEqual(entry.nameOffset, tableOffset + synthetic.stringOffsets[name]!)
                    XCTAssertEqual(entry.objects.map(\.offset), headers.map { tableOffset + Int($0.clsOffset) })
                    XCTAssertEqual(entry.objects.map(\.headerInfoOffset), headers.map { tableOffset + Int($0.hiOffset) })
                }

                let string = try XCTUnwrap(table._entry(named: "NSString", reader: reader))
                XCTAssertEqual(string.objects.map { $0.headerInfoIndex(in: headerOptimization) }, [1, 2])

                XCTAssertNil(table._entry(named: "NSDictionary", reader: reader))
                XCTAssertEqual(table._geometry.duplicateCount(reader: reader), 2)
                XCTAssertEqual(Set(table._entries(reader: reader).map(\.name)), Set(values.keys))
            }
        }
    }

    func testProtocolTable() throws {
        for version in [13, 15] {
            let values: [String: Int32] = [
                "NSObject": 0x200,
                "NSCopying": 0x280,
                "NSCoding": -0x300
            ]
            let synthetic = SyntheticTable(version: version, keys: Array(values.keys), values: .protocols(values))
            let table = OldObjCProtocolHashTable(
                layout: synthetic.layout,
                offset: tableOffset,
                optimizationVersion: version
            )

            try synthetic.withReader { reader in
                for (name, offset) in values {
                    let entry = try XCTUnwrap(table._entry(named: name, reader: reader), "\(name) v\(version)")
                    XCTAssertEqual(entry.offset, tableOffset + Int(offset))
                }
                XCTAssertNil(table._entry(named: "NSSecureCoding", reader: reader))
                XCTAssertEqual(Set(table._entries(reader: reader).map(\.name)), Set(values.keys))
            }
        }
    }

    func testProtocol2Table() throws {
        for version in [15] {
            // objc_protocolopt2_t has the same layout as objc_clsopt_t
            let values: [String: [objc_classheader_t]] = [
                "NSObject": [
                    .init(clsOffset: 0x200, hiOffset: 0x40),
                    .init(clsOffset: 0x200, hiOffset: 0x50)
                ],
                "NSCopying": [.init(clsOffset: 0x280, hiOffset: 0x60)]
            ]
            let synthetic = SyntheticTable(version: version, keys: Array(values.keys), values: .classes(values))
            let table = OldObjCProtocolHashTable2(
                layout: synthetic.layout,
                offset: tableOffset,
                optimizationVersion: version
            )

            try synthetic.withReader { reader in
                for (name, headers) in values {
                    let entry = try XCTUnwrap(table._entry(named: name, reader: reader), name)
                    XCTAssertEqual(entry.objects.map(\.offset), headers.map { tableOffset + Int($0.clsOffset) })
                    XCTAssertEqual(entry.objects.map(\.headerInfoOffset), headers.map { tableOffset + Int($0.hiOffset) })
                }
                XCTAssertNil(table._entry(named: "NSCoding", reader: reader))
                XCTAssertEqual(table._geometry.duplicateCount(reader: reader), 2)
            }
        }
    }

    /// `objc_opt_t` version 15 points to either `objc_protocolopt_t` (before dyld-732)
    /// or `objc_protocolopt2_t` (since dyld-732), and the other offset is 0.
    func testObjCOpt15ProtocolTables() throws {
        let protocols = SyntheticTable(
            version: 15,
            keys: ["NSObject", "NSCopying"],
            values: .protocols(["NSObject": 0x200, "NSCopying": 0x280])
        )
        let protocols2 = SyntheticTable(
            version: 15,
            keys: ["NSObject", "NSCopying"],
            values: .classes([
                "NSObject": [.init(clsOffset: 0x200, hiOffset: 0x40)],
                "NSCopying": [.init(clsOffset: 0x280, hiOffset: 0x50)]
            ])
        )

        let optOffset = 0x1000
        let protocolsOffset = 0x2000
        let protocols2Offset = 0x4000

        for isLate in [false, true] {
            var opt = objc_opt_t_15()
            opt.version = 15
            opt.protocolopt_offset = isLate ? 0 : Int32(protocolsOffset - optOffset)
            opt.protocolopt2_offset = isLate ? Int32(protocols2Offset - optOffset) : 0

            try SyntheticCache.withLoadedCache(
                contents: [
                    (optOffset, withUnsafeBytes(of: opt) { Array($0) }),
                    (protocolsOffset, protocols.bytes),
                    (protocols2Offset, protocols2.bytes)
                ]
            ) { cache in
                let optimization = OldObjCOptimization15(layout: opt, offset: optOffset)
                if isLate {
                    XCTAssertNil(optimization.protocolHashTable(in: cache))
                    let table = try XCTUnwrap(optimization.protocolHashTable2(in: cache))
                    XCTAssertEqual(table.offset, protocols2Offset)
                    let entry = try XCTUnwrap(table.entry(named: "NSCopying", in: cache))
                    XCTAssertEqual(entry.objects.map(\.offset), [protocols2Offset + 0x280])
                } else {
                    XCTAssertNil(optimization.protocolHashTable2(in: cache))
                    let table = try XCTUnwrap(optimization.protocolHashTable(in: cache))
                    XCTAssertEqual(table.offset, protocolsOffset)
                    let entry = try XCTUnwrap(table.entry(named: "NSCopying", in: cache))
                    XCTAssertEqual(entry.offset, protocolsOffset + 0x280)
                }
            }
        }
    }

    /// Caches built by dyld-433 and earlier have no `sharedRegionStart` in the header,
    /// so file-backed reads resolve the main cache base from the first mapping.
    func testLegacyFileBackedCache() throws {
        let selectors = SyntheticTable(version: 15, keys: ["alloc", "init"], values: .none)
        let classes = SyntheticTable(
            version: 15,
            keys: ["NSObject", "NSString"],
            values: .classes([
                "NSObject": [.init(clsOffset: 0x200, hiOffset: 0x40)],
                "NSString": [
                    .init(clsOffset: 0x300, hiOffset: 0x50),
                    .init(clsOffset: 0x380, hiOffset: 0x60)
                ]
            ])
        )
        let protocols2 = SyntheticTable(
            version: 15,
            keys: ["NSCopying"],
            values: .classes(["NSCopying": [.init(clsOffset: 0x280, hiOffset: 0x40)]])
        )

        let optOffset = 0x1000
        let selectorsOffset = 0x2000
        let classesOffset = 0x3000
        let protocols2Offset = 0x4000

        var opt = objc_opt_t_15()
        opt.version = 15
        opt.selopt_offset = Int32(selectorsOffset - optOffset)
        opt.clsopt_offset = Int32(classesOffset - optOffset)
        opt.protocolopt2_offset = Int32(protocols2Offset - optOffset)
        let optimization = OldObjCOptimization15(layout: opt, offset: optOffset)

        try SyntheticCache.withLegacyCacheFile(
            baseAddress: 0x1800_0000,
            contents: [
                (optOffset, withUnsafeBytes(of: opt) { Array($0) }),
                (selectorsOffset, selectors.bytes),
                (classesOffset, classes.bytes),
                (protocols2Offset, protocols2.bytes)
            ]
        ) { url in
            let cache = try DyldCache(url: url)
            XCTAssertFalse(cache.mainCacheHeader.hasProperty(\.sharedRegionStart))

            let selectorTable = try XCTUnwrap(optimization.selectorHashTable(in: cache))
            let alloc = try XCTUnwrap(selectorTable.selector(named: "alloc", in: cache))
            XCTAssertEqual(alloc.offset, selectorsOffset + selectors.stringOffsets["alloc"]!)
            XCTAssertEqual(Set(try XCTUnwrap(selectorTable.selectors(in: cache)).map(\.name)), ["alloc", "init"])

            let classTable = try XCTUnwrap(optimization.classHashTable(in: cache))
            let string = try XCTUnwrap(classTable.entry(named: "NSString", in: cache))
            XCTAssertEqual(string.objects.map(\.offset), [classesOffset + 0x300, classesOffset + 0x380])
            XCTAssertEqual(classTable.duplicateCount(in: cache), 2)

            XCTAssertNil(optimization.protocolHashTable(in: cache))
            let protocolTable = try XCTUnwrap(optimization.protocolHashTable2(in: cache))
            XCTAssertEqual(
                protocolTable.entry(named: "NSCopying", in: cache)?.objects.map(\.offset),
                [protocols2Offset + 0x280]
            )

            let fullCache = try FullDyldCache(url: url)
            XCTAssertEqual(
                optimization.selectorHashTable(in: fullCache)?.selector(named: "init", in: fullCache)?.offset,
                selectorsOffset + selectors.stringOffsets["init"]!
            )
            XCTAssertEqual(
                optimization.classHashTable(in: fullCache)?.entry(named: "NSObject", in: fullCache)?.objects.map(\.offset),
                [classesOffset + 0x200]
            )
        }
    }
}

// MARK: - Synthetic cache

/// Places contents in memory after a minimal dyld cache header.
private enum SyntheticCache {

    /// Writes a single-file cache whose header ends after `imagesTextCount` like dyld-433,
    /// so it has no `sharedRegionStart`. The only mapping starts at `baseAddress` and file offset 0.
    static func withLegacyCacheFile(
        baseAddress: UInt64,
        contents: [(offset: Int, bytes: [UInt8])],
        _ body: (URL) throws -> Void
    ) throws {
        let mappingOffset = MemoryLayout<dyld_cache_header>.offset(of: \.imagesTextCount)!
            + MemoryLayout<UInt64>.size
        let size = max(0x1000, contents.map { $0.offset + $0.bytes.count }.max() ?? 0)
        var data = Data(repeating: 0, count: size)

        var header = dyld_cache_header()
        withUnsafeMutableBytes(of: &header.magic) { magic in
            magic.copyBytes(from: Array("dyld_v1   arm64".utf8))
        }
        header.mappingOffset = UInt32(mappingOffset)
        header.mappingCount = 1
        withUnsafeBytes(of: header) { bytes in
            data.replaceSubrange(0 ..< mappingOffset, with: bytes.prefix(mappingOffset))
        }

        var mapping = dyld_cache_mapping_info()
        mapping.address = baseAddress
        mapping.size = UInt64(size)
        withUnsafeBytes(of: mapping) { bytes in
            data.replaceSubrange(mappingOffset ..< mappingOffset + bytes.count, with: bytes)
        }

        for (offset, bytes) in contents {
            data.replaceSubrange(offset ..< offset + bytes.count, with: bytes)
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("dyld_shared_cache_arm64")
        try data.write(to: url)
        try body(url)
    }

    static func withLoadedCache(
        contents: [(offset: Int, bytes: [UInt8])],
        _ body: (DyldCacheLoaded) throws -> Void
    ) throws {
        let size = contents.map { $0.offset + $0.bytes.count }.max() ?? 0
        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: max(size, MemoryLayout<dyld_cache_header>.size),
            alignment: 16
        )
        defer { buffer.deallocate() }
        buffer.initializeMemory(as: UInt8.self, repeating: 0, count: max(size, MemoryLayout<dyld_cache_header>.size))

        var header = dyld_cache_header()
        withUnsafeMutableBytes(of: &header.magic) { magic in
            let value = Array("dyld_v1   arm64".utf8)
            magic.copyBytes(from: value)
        }
        buffer.storeBytes(of: header, as: dyld_cache_header.self)
        for (offset, bytes) in contents {
            bytes.withUnsafeBytes {
                buffer.advanced(by: offset).copyMemory(from: $0.baseAddress!, byteCount: $0.count)
            }
        }

        let cache = try DyldCacheLoaded(ptr: UnsafeRawPointer(buffer))
        try body(cache)
    }
}

// MARK: - Synthetic table

/// Builds a minimal `objc_stringhash_t` based table.
///
/// `mask` is 0 and `scramble` is all zero, so the bucket index is `lookup8(key, salt) >> shift`.
/// A salt that maps each key to a distinct bucket is searched.
private struct SyntheticTable {
    enum Values {
        case none
        case classes([String: [objc_classheader_t]])
        case protocols([String: Int32])
    }

    let layout: objc_stringhash_t
    let bytes: [UInt8]
    /// offsets of strings from start of the table
    let stringOffsets: [String: Int]

    init(version: Int, keys: [String], values: Values) {
        let capacity = 4
        let shift: UInt32 = 62
        precondition(keys.count < capacity) // keep an empty bucket

        var salt: UInt64 = 0
        var indices: [String: Int] = [:]
        repeat {
            salt += 1
            indices = Dictionary(uniqueKeysWithValues: keys.map {
                ($0, Int(PerfectHash.lookup8($0, level: salt) >> shift))
            })
        } while Set(indices.values).count != keys.count

        var layout = objc_stringhash_t()
        layout.capacity = UInt32(capacity)
        layout.occupied = UInt32(keys.count)
        layout.shift = shift
        layout.mask = 0
        layout.salt = salt
        self.layout = layout

        let headerSize = MemoryLayout<objc_stringhash_t>.size
        let emptyStringOffset: Int32 = version == 12
            ? Int32(MemoryLayout<objc_stringhash_t>.offset(of: \.unused1)!)
            : 0

        // tab[mask+1], checkbytes[capacity], offsets[capacity]
        let tabSize = 1
        let checkBytesOffset = headerSize + tabSize
        let stringOffsetsOffset = checkBytesOffset + capacity
        let valuesOffset = stringOffsetsOffset + 4 * capacity

        var valuesBytes: [UInt8] = []
        switch values {
        case .none:
            break
        case let .classes(classes):
            var headers = [objc_classheader_t](repeating: .init(clsOffset: 0, hiOffset: 0), count: capacity)
            var duplicates: [objc_classheader_t] = []
            for (name, list) in classes {
                let index = indices[name]!
                if list.count == 1 {
                    headers[index] = list[0]
                } else {
                    headers[index] = .init(
                        clsOffset: Int32(list.count << 1 | 1),
                        hiOffset: Int32(duplicates.count)
                    )
                    duplicates += list
                }
            }
            for header in headers {
                valuesBytes += Self.bytes(of: header.clsOffset) + Self.bytes(of: header.hiOffset)
            }
            valuesBytes += Self.bytes(of: UInt32(duplicates.count))
            for header in duplicates {
                valuesBytes += Self.bytes(of: header.clsOffset) + Self.bytes(of: header.hiOffset)
            }
        case let .protocols(protocols):
            var offsets = [Int32](repeating: 0, count: capacity)
            for (name, offset) in protocols {
                offsets[indices[name]!] = offset
            }
            for offset in offsets {
                valuesBytes += Self.bytes(of: offset)
            }
        }

        var checkBytes = [UInt8](repeating: 0, count: capacity)
        var stringOffsetsList = [Int32](repeating: emptyStringOffset, count: capacity)
        var strings: [UInt8] = []
        var stringOffsets: [String: Int] = [:]
        let stringsOffset = valuesOffset + valuesBytes.count
        for key in keys {
            let index = indices[key]!
            let utf8 = Array(key.utf8)
            checkBytes[index] = ((utf8[0] & 0x7) << 5) | (UInt8(truncatingIfNeeded: utf8.count) & 0x1f)
            let offset = stringsOffset + strings.count
            stringOffsetsList[index] = Int32(offset)
            stringOffsets[key] = offset
            strings += utf8 + [0]
        }
        self.stringOffsets = stringOffsets

        var bytes = withUnsafeBytes(of: layout) { Array($0) }
        bytes += [UInt8](repeating: 0, count: tabSize)
        bytes += checkBytes
        for offset in stringOffsetsList {
            bytes += Self.bytes(of: offset)
        }
        bytes += valuesBytes
        bytes += strings
        precondition(bytes.count == stringsOffset + strings.count)
        self.bytes = bytes
    }

    func withReader(_ body: (_ObjCHashTableMemoryReader) throws -> Void) rethrows {
        try bytes.withUnsafeBytes {
            try body(.init(basePointer: $0.baseAddress!))
        }
    }

    private static func bytes<T: FixedWidthInteger>(of value: T) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }
}
