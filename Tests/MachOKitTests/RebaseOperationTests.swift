//
//  RebaseOperationTests.swift
//  MachOKit
//

import XCTest
@testable import MachOKit

final class RebaseOperationTests: XCTestCase {
    private func checkIterators(_ bytes: [UInt8], expected: [RebaseOpcode]) {
        func check<I: IteratorProtocol>(_ input: I) where I.Element == RebaseOperation {
            var iterator = input
            for opcode in expected {
                XCTAssertEqual(iterator.next()?.opcode, opcode, "\(bytes)")
            }
            XCTAssertNil(iterator.next(), "\(bytes)")
            XCTAssertNil(iterator.next(), "\(bytes)")
        }

        let file = MachOFile.RebaseOperations(
            data: Data(bytes), rebaseOffset: 0, rebaseSize: bytes.count
        )
        check(file.makeIterator())
        bytes.withUnsafeBufferPointer { buffer in
            let image = MachOImage.RebaseOperations(
                basePointer: buffer.baseAddress!, rebaseSize: buffer.count
            )
            check(image.makeIterator())
        }
    }

    func testIteratorsStayFinishedAfterDecodeFailure() {
        checkIterators([0xF0, 0x51], expected: []) // unknown opcode

        // If decoding resumes at the overflowing ULEB128, the first 0x80
        // becomes a DO_REBASE_ULEB_TIMES_SKIPPING_ULEB instruction.
        let overflow = [UInt8](repeating: 0x80, count: 9) + [0x02]
        checkIterators([0x30] + overflow + [0x01], expected: [])
        checkIterators([0x80, 0x01] + overflow + [0x01], expected: [])
    }

    func testDoneIsReturnedOnceAndEndsIteration() {
        checkIterators([0x51, 0x00, 0x51], expected: [.do_rebase_imm_times, .done])
    }
}
