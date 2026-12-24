//
//  ClassicBindingSymbol.swift
//  MachOKit
//
//  Created by p-x9 on 2025/03/04
//
//

import Foundation

public struct ClassicBindingSymbol: Sendable {
    public let type: ClassicBindType
    /// Unslid virtual memory address of the bound location.
    public let address: UInt64
    public let symbolIndex: Int
    /// Addend stored in the bound location.
    ///
    /// For a `MachOImage` that dyld has already bound, the location holds the
    /// resolved address, so this is that address instead of the addend.
    public let addend: Int64

    /// Creates a classic binding from its type, address, symbol index, and addend.
    public init(type: ClassicBindType, address: UInt64, symbolIndex: Int, addend: Int64) {
        self.type = type
        self.address = address
        self.symbolIndex = symbolIndex
        self.addend = addend
    }
}
