//
//  BindOperationTests.swift
//  MachOKit
//

import XCTest
@testable import MachOKit

final class BindOperationTests: XCTestCase {
    private func operations(_ bytes: [UInt8]) -> [BindOperation] {
        bytes.withUnsafeBufferPointer { buffer in
            var operations: [BindOperation] = []
            var nextOffset = 0
            while let operation = BindOperation.readNext(
                basePointer: buffer.baseAddress!,
                bindSize: buffer.count,
                nextOffset: &nextOffset
            ) {
                operations.append(operation)
            }
            return operations
        }
    }

    func testKnownSpecialOrdinals() {
        let specials = operations([0x30, 0x3F, 0x3E, 0x3D]).map { operation -> BindSpecial? in
            guard case let .set_dylib_special_imm(special) = operation else { return nil }
            return special
        }
        XCTAssertEqual(
            specials,
            [.dylib_self, .dylib_main_executable, .dylib_flat_lookup, .dylib_weak_lookup]
        )
    }

    func testUnknownSpecialOrdinalEndsIteration() {
        // the immediates 0x1...0xC are the ordinals -15...-4
        for imm in UInt8(0x1)...0xC {
            let operations = operations([0x11, 0x30 | imm, 0x90])
            XCTAssertEqual(operations.map(\.opcode), [.set_dylib_ordinal_imm])
        }
    }

    func testIteratorsStayFinishedAfterDecodeFailure() {
        let vectors: [[UInt8]] = [
            [0xE0, 0x90],       // unknown opcode
            [0xD2, 0x90],       // unknown threaded subopcode
            [0x31, 0x90],       // unknown special ordinal
            [0x20, 0x90],       // truncated ULEB128
            [0x60, 0x90],       // truncated SLEB128
            [0x40, 0x90],       // unterminated symbol
            [0xC0, 0x01, 0x90]  // truncated skip after a valid count
        ]
        for bytes in vectors {
            func check<I: IteratorProtocol>(_ input: I) where I.Element == BindOperation {
                var iterator = input
                XCTAssertNil(iterator.next(), "\(bytes)")
                // The trailing 0x90 must never be decoded as DO_BIND.
                XCTAssertNil(iterator.next(), "\(bytes)")
            }

            let file = MachOFile.BindOperations(
                data: Data(bytes), bindOffset: 0, bindSize: bytes.count
            )
            check(file.makeIterator())
            bytes.withUnsafeBufferPointer { buffer in
                let image = MachOImage.BindOperations(
                    basePointer: buffer.baseAddress!, bindSize: buffer.count
                )
                check(image.makeIterator())
            }
        }
    }
}
