//
//  DyldChainedImport.swift
//
//
//  Created by p-x9 on 2024/01/11.
//  
//

import Foundation
import MachOKitC

public enum DyldChainedImport: Sendable {
    case general(DyldChainedImportGeneral)
    case addend(DyldChainedImportAddend)
    case addend64(DyldChainedImportAddend64)

    public var info: any DyldChainedImportProtocol {
        switch self {
        case let .general(info): info
        case let .addend(info): info
        case let .addend64(info): info
        }
    }
}

public struct DyldChainedImportGeneral: DyldChainedImportProtocol {
    public typealias Layout = dyld_chained_import

    public var layout: Layout

    /// Creates a wrapper for the given C layout.
    public init(layout: Layout) {
        self.layout = layout
    }

    /// Library ordinal in the range `-15 ... 240`.
    ///
    /// Like dyld, only raw values above `0xF0` are treated as negative.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/mach_o/ChainedFixups.cpp#L105-L109)
    public var libraryOrdinal: Int {
        let ordinal = UInt8(layout.lib_ordinal)
        return ordinal > 0xF0 ? Int(Int8(bitPattern: ordinal)) : Int(ordinal)
    }

    public var isWeakImport: Bool {
        layout.weak_import != 0
    }

    public var nameOffset: Int {
        numericCast(layout.name_offset)
    }

    public var addend: Int64 {
        0
    }
}

public struct DyldChainedImportAddend: DyldChainedImportProtocol {
    public typealias Layout = dyld_chained_import_addend

    public var layout: Layout

    /// Creates a wrapper for the given C layout.
    public init(layout: Layout) {
        self.layout = layout
    }

    /// Library ordinal in the range `-15 ... 240`.
    ///
    /// Like dyld, only raw values above `0xF0` are treated as negative.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/mach_o/ChainedFixups.cpp#L119-L123)
    public var libraryOrdinal: Int {
        let ordinal = UInt8(layout.lib_ordinal)
        return ordinal > 0xF0 ? Int(Int8(bitPattern: ordinal)) : Int(ordinal)
    }

    public var isWeakImport: Bool {
        layout.weak_import != 0
    }

    public var nameOffset: Int {
        numericCast(layout.name_offset)
    }

    public var addend: Int64 {
        numericCast(layout.addend)
    }
}

public struct DyldChainedImportAddend64: DyldChainedImportProtocol {
    public typealias Layout = dyld_chained_import_addend64

    public var layout: Layout

    /// Creates a wrapper for the given C layout.
    public init(layout: Layout) {
        self.layout = layout
    }

    /// Library ordinal in the range `-15 ... 65520`.
    ///
    /// Like dyld, only raw values above `0xFFF0` are treated as negative.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/mach_o/ChainedFixups.cpp#L133-L137)
    public var libraryOrdinal: Int {
        let ordinal = UInt16(layout.lib_ordinal)
        return ordinal > 0xFFF0 ? Int(Int16(bitPattern: ordinal)) : Int(ordinal)
    }

    public var isWeakImport: Bool {
        layout.weak_import != 0
    }

    public var nameOffset: Int {
        numericCast(layout.name_offset)
    }

    /// Signed addend of the import.
    ///
    /// `dyld_chained_import_addend64.addend` is declared as `uint64_t`, but
    /// dyld treats it as a two's complement value, so a negative addend such
    /// as `-8` is stored as `0xFFFF_FFFF_FFFF_FFF8`.
    public var addend: Int64 {
        Int64(bitPattern: layout.addend)
    }
}

extension DyldChainedImportGeneral {
    public var swapped: Self {
        var layout = self.layout
        return withUnsafeMutablePointer(to: &layout) {
            let ptr = UnsafeMutableRawPointer(mutating: $0)
            let bytes = UnsafeMutableBufferPointer(
                start: ptr
                    .assumingMemoryBound(to: UInt32.self),
                count: 1
            )
            bytes[0] = bytes[0].byteSwapped

            return .init(
                layout: ptr
                    .assumingMemoryBound(to: Layout.self)
                    .pointee
            )
        }
    }
}

extension DyldChainedImportAddend {
    public var swapped: Self {
        var layout = self.layout
        return withUnsafeMutablePointer(to: &layout) {
            let ptr = UnsafeMutableRawPointer(mutating: $0)
            let bytes = UnsafeMutableBufferPointer(
                start: ptr
                    .assumingMemoryBound(to: UInt32.self),
                count: layoutSize / MemoryLayout<UInt32>.size
            )
            bytes[0] = bytes[0].byteSwapped
            bytes[1] = bytes[1].byteSwapped

            return .init(
                layout: ptr
                    .assumingMemoryBound(to: Layout.self)
                    .pointee
            )
        }
    }
}

extension DyldChainedImportAddend64 {
    public var swapped: Self {
        var layout = self.layout
        return withUnsafeMutablePointer(to: &layout) {
            let ptr = UnsafeMutableRawPointer(mutating: $0)
            let bytes = UnsafeMutableBufferPointer(
                start: ptr
                    .assumingMemoryBound(to: UInt64.self),
                count: layoutSize / MemoryLayout<UInt64>.size
            )
            bytes[0] = bytes[0].byteSwapped
            bytes[1] = bytes[1].byteSwapped

            return .init(
                layout: ptr
                    .assumingMemoryBound(to: Layout.self)
                    .pointee
            )
        }
    }
}
