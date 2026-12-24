//
//  BindingSymbol.swift
//
//
//  Created by p-x9 on 2023/12/13.
//
//

import Foundation

public struct BindingSymbol: Sendable {
    public let type: BindType
    public let libraryOrdinal: Int
    public let segmentIndex: UInt
    public let segmentOffset: UInt64
    public let addend: Int64
    public let symbolName: String

    /// Creates a binding with its library ordinal and segment location.
    public init(
        type: BindType,
        libraryOrdinal: Int,
        segmentIndex: UInt,
        segmentOffset: UInt64,
        addend: Int64,
        symbolName: String
    ) {
        self.type = type
        self.libraryOrdinal = libraryOrdinal
        self.segmentIndex = segmentIndex
        self.segmentOffset = segmentOffset
        self.addend = addend
        self.symbolName = symbolName
    }
}

extension BindingSymbol {
    public var bindSpecial: BindSpecial? {
        guard let rawValue = BindSpecial.RawValue(exactly: libraryOrdinal) else {
            return nil
        }
        return .init(rawValue: rawValue)
    }

    public func library(in machO: MachOImage) -> Dylib? {
        if let bindSpecial {
            if bindSpecial == .dylib_self {
                let idDylib = machO.loadCommands.idDylib
                return idDylib?.dylib(cmdsStart: machO.cmdsStartPtr)
            }
            return nil
        }

        guard libraryOrdinal > 0 else { return nil }
        let index = libraryOrdinal - 1
        guard machO.dependencies.indices.contains(index) else {
            return nil
        }
        return machO.dependencies[index].dylib
    }

    public func library(in machO: MachOFile) -> Dylib? {
        if let bindSpecial {
            if bindSpecial == .dylib_self {
                let idDylib = machO.loadCommands.idDylib
                return idDylib?.dylib(in: machO)
            }
        }

        guard libraryOrdinal > 0 else { return nil }
        let index = libraryOrdinal - 1
        guard machO.dependencies.indices.contains(index) else {
            return nil
        }
        return machO.dependencies[index].dylib
    }
}

extension BindingSymbol {
    public func segment64(in machO: MachOImage) -> SegmentCommand64? {
        let index = Int(segmentIndex)
        return machO.segments64.element(at: index)
    }

    public func segment32(in machO: MachOImage) -> SegmentCommand? {
        let index = Int(segmentIndex)
        return machO.segments32.element(at: index)
    }

    public func segment64(in machO: MachOFile) -> SegmentCommand64? {
        let index = Int(segmentIndex)
        return machO.segments64.element(at: index)
    }

    public func segment32(in machO: MachOFile) -> SegmentCommand? {
        let index = Int(segmentIndex)
        return machO.segments32.element(at: index)
    }
}

extension  BindingSymbol {
    public func section64(in machO: MachOImage) -> Section64? {
        guard let segment = segment64(in: machO) else { return nil  }
        return segment.section(
            at: segmentOffset,
            cmdsStart: machO.cmdsStartPtr
        )
    }

    public func section32(in machO: MachOImage) -> Section? {
        guard let segment = segment32(in: machO) else { return nil  }
        return segment.section(
            at: segmentOffset,
            cmdsStart: machO.cmdsStartPtr
        )
    }

    public func section64(in machO: MachOFile) -> Section64? {
        guard let segment = segment64(in: machO) else { return nil }
        return segment.section(at: segmentOffset, in: machO)
    }

    public func section32(in machO: MachOFile) -> Section? {
        guard let segment = segment32(in: machO) else { return nil  }
        return segment.section(at: segmentOffset, in: machO)
    }
}

extension BindingSymbol {
    /// Unslid virtual memory address of the location: the segment's
    /// `vmaddr` plus ``segmentOffset``, or `nil` if the segment is missing
    /// or the sum overflows.
    public func address(in machO: MachOImage) -> UInt64? {
        if machO.is64Bit, let segment = segment64(in: machO) {
            return segment.unslidAddress(atOffset: segmentOffset)
        } else if let segment = segment32(in: machO) {
            return segment.unslidAddress(atOffset: segmentOffset)
        }
        return nil
    }

    /// Unslid virtual memory address of the location: the segment's
    /// `vmaddr` plus ``segmentOffset``, or `nil` if the segment is missing
    /// or the sum overflows.
    public func address(in machO: MachOFile) -> UInt64? {
        if machO.is64Bit, let segment = segment64(in: machO) {
            return segment.unslidAddress(atOffset: segmentOffset)
        } else if let segment = segment32(in: machO) {
            return segment.unslidAddress(atOffset: segmentOffset)
        }
        return nil
    }
}
