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

    func testUnknownSpecialOrdinalKeepsReturningNil() {
        let bytes: [UInt8] = [0x31, 0x90]
        bytes.withUnsafeBufferPointer { buffer in
            var nextOffset = 0
            for _ in 0..<3 {
                let operation = BindOperation.readNext(
                    basePointer: buffer.baseAddress!,
                    bindSize: buffer.count,
                    nextOffset: &nextOffset
                )
                XCTAssertNil(operation)
            }
        }
    }
}
