//
//  FunctionStart.swift
//
//
//  Created by p-x9 on 2024/01/07.
//
//

import Foundation

public struct FunctionStart: Sendable {
    /// Unslid virtual memory address of the function start.
    ///
    /// It is the `__TEXT` segment's `vmaddr` plus the accumulated
    /// `LC_FUNCTION_STARTS` deltas, so it equals an offset from the mach
    /// header only when `__TEXT` starts at vmaddr 0, as in standalone
    /// (non-cache) dylibs. Executables usually start at 0x1_0000_0000.
    public let offset: UInt64

    /// Creates a function start with the offset described by ``offset``.
    public init(offset: UInt64) {
        self.offset = offset
    }
}

extension FunctionStart {
    internal static func readNext(
        basePointer: UnsafePointer<UInt8>,
        functionStartsSize: Int,
        lastFunctionOffset: UInt64,
        nextOffset: inout Int
    ) -> FunctionStart? {
        guard nextOffset < functionStartsSize else { return nil }

        guard let additionalOffset = basePointer.readULEB128(at: &nextOffset, maxOffset: functionStartsSize) else {
            return nil
        }

        // The list ends with a zero delta. What follows is padding to pointer alignment.
        guard additionalOffset != 0 else {
            nextOffset = functionStartsSize
            return nil
        }

        return .init(offset: lastFunctionOffset &+ additionalOffset)
    }
}
