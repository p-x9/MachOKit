//
//  ObjCHashTableDuplicateRangeTests.swift
//  MachOKit
//
//  Created by p-x9 on 2026/12/03
//
//

import XCTest
@testable import MachOKit
import MachOKitC

/// Tests that duplicate buckets of class / protocol tables are read
/// only within `duplicateOffsets[duplicateCount]`.
final class ObjCHashTableDuplicateRangeTests: XCTestCase {
    /// `objectOffsets[capacity]` starts at 16, `duplicateCount` at 32 and `duplicateOffsets` at 36
    let geometry = _ObjCStringHashTableGeometry(
        capacity: 2,
        shift: 0,
        mask: 0,
        salt: 0,
        scrambleOffset: 0,
        tabOffset: 5
    )

    func testGeometry() {
        XCTAssertEqual(geometry.objectOffsetsOffset, 16)
        XCTAssertEqual(geometry.duplicateCountOffset, 32)
        XCTAssertEqual(geometry.duplicateOffsetsOffset, 36)
    }

    func testObjectHashTable() {
        // objc_object_hash_table_duplicate
        func duplicate(index: UInt64, count: UInt64) -> UInt64 {
            1 | index << 1 | count << 48
        }
        // objc_object_hash_table_object
        func object(offset: UInt64, dylibIndex: UInt64) -> UInt64 {
            offset << 1 | dylibIndex << 48
        }
        let duplicates = [
            object(offset: 0x1000, dylibIndex: 1),
            object(offset: 0x2000, dylibIndex: 2)
        ]

        func objects(index: UInt64, count: UInt64) -> [ObjCHashTableObject]? {
            withTable(
                buckets: [duplicate(index: index, count: count), 0],
                duplicates: duplicates
            ) {
                geometry.objects(at: 0, reader: $0)
            }
        }

        let valid = objects(index: 0, count: 2)
        XCTAssertEqual(valid?.map(\.offset), [0x1000, 0x2000])
        XCTAssertEqual(valid?.map(\.dylibObjCIndex), [1, 2])
        XCTAssertEqual(objects(index: 1, count: 1)?.map(\.offset), [0x2000])

        // beyond `duplicateCount`
        XCTAssertNil(objects(index: 1, count: 2))
        XCTAssertNil(objects(index: 3, count: 0))
        XCTAssertNil(objects(index: 0, count: 0xFFFF))
        XCTAssertNil(objects(index: 1 << 46, count: 1))
    }

    func testOldObjectHashTable() {
        let tableOffset = 0x1000
        let duplicates: [objc_classheader_t] = [
            .init(clsOffset: 0x200, hiOffset: 0x40),
            .init(clsOffset: 0x300, hiOffset: 0x50)
        ]

        func classHeaders(clsOffset: Int32, hiOffset: Int32) -> [OldObjCHashTableObject]? {
            withTable(
                buckets: [Self.raw(.init(clsOffset: clsOffset, hiOffset: hiOffset)), 0],
                duplicates: duplicates.map(Self.raw)
            ) {
                geometry.classHeaders(at: 0, tableOffset: tableOffset, reader: $0)
            }
        }
        func duplicateClsOffset(count: Int32) -> Int32 {
            count << 1 | 1
        }

        let valid = classHeaders(clsOffset: duplicateClsOffset(count: 2), hiOffset: 0)
        XCTAssertEqual(valid?.map(\.offset), [tableOffset + 0x200, tableOffset + 0x300])
        XCTAssertEqual(valid?.map(\.headerInfoOffset), [tableOffset + 0x40, tableOffset + 0x50])
        XCTAssertEqual(
            classHeaders(clsOffset: duplicateClsOffset(count: 1), hiOffset: 1)?.map(\.offset),
            [tableOffset + 0x300]
        )

        // beyond `duplicateCount`
        XCTAssertNil(classHeaders(clsOffset: duplicateClsOffset(count: 2), hiOffset: 1))
        XCTAssertNil(classHeaders(clsOffset: duplicateClsOffset(count: 0), hiOffset: 3))
        // negative index
        XCTAssertNil(classHeaders(clsOffset: duplicateClsOffset(count: 1), hiOffset: -1))
        // count of `0x7FFFFFFF`, which must be rejected before reserving capacity
        XCTAssertNil(classHeaders(clsOffset: -1, hiOffset: 0))
    }
}

extension ObjCHashTableDuplicateRangeTests {
    /// Builds a table with `objectOffsets`, `duplicateCount` and `duplicateOffsets`
    /// placed according to `geometry`. Other parts are zero-filled.
    private func withTable<R>(
        buckets: [UInt64],
        duplicates: [UInt64],
        _ body: (_ObjCHashTableMemoryReader) -> R
    ) -> R {
        precondition(buckets.count == geometry.capacity)
        var bytes = [UInt8](repeating: 0, count: geometry.objectOffsetsOffset)
        for value in buckets {
            bytes += Self.bytes(of: value)
        }
        bytes += Self.bytes(of: UInt32(duplicates.count))
        for value in duplicates {
            bytes += Self.bytes(of: value)
        }
        precondition(bytes.count == geometry.duplicateOffsetsOffset + 8 * duplicates.count)
        // trailing bytes that reads beyond `duplicateOffsets` would hit
        bytes += [UInt8](repeating: 0xAB, count: 64)

        return bytes.withUnsafeBytes {
            body(.init(basePointer: $0.baseAddress!))
        }
    }

    private static func raw(_ header: objc_classheader_t) -> UInt64 {
        UInt64(UInt32(bitPattern: header.clsOffset))
            | UInt64(UInt32(bitPattern: header.hiOffset)) << 32
    }

    private static func bytes<T: FixedWidthInteger>(of value: T) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }
}
