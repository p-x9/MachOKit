//
//  Rebase.swift
//
//
//  Created by p-x9 on 2023/12/15.
//
//

import Foundation

public struct Rebase: Sendable {
    public let type: RebaseType
    public let segmentIndex: Int
    public let segmentOffset: UInt
    /// Whether a `.pointer` rebase targets a 64-bit slot.
    ///
    /// Opcode-based rebases use the image's pointer width. Classic local
    /// relocations can mix widths, as in x86_64 kernel collections.
    public let is64BitPointer: Bool

    /// Creates a rebase with its type, segment location, and pointer width.
    public init(
        type: RebaseType,
        segmentIndex: Int,
        segmentOffset: UInt,
        is64BitPointer: Bool
    ) {
        self.type = type
        self.segmentIndex = segmentIndex
        self.segmentOffset = segmentOffset
        self.is64BitPointer = is64BitPointer
    }
}

extension Rebase {
    /// The number of bytes to slide at the rebase location.
    public var size: Int {
        switch type {
        case .pointer: is64BitPointer ? 8 : 4
        case .text_absolute32, .text_pcrel32: 4
        }
    }
}

extension Rebase {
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

extension Rebase {
    public func section64(in machO: MachOImage) -> Section64? {
        guard let segment = segment64(in: machO) else { return nil  }
        let sections = segment.sections(cmdsStart: machO.cmdsStartPtr)

        let segmentStart = UInt(segment.vmaddr)
        return sections.first(where: { section in
            let offset = UInt(section.layout.offset)
            let size = UInt(section.layout.size)
            if offset <= segmentStart + segmentOffset &&
                segmentStart + segmentOffset < offset + size {
                return true
            } else {
                return false
            }
        })
    }

    public func section32(in machO: MachOImage) -> Section? {
        guard let segment = segment32(in: machO) else { return nil  }
        let sections = segment.sections(cmdsStart: machO.cmdsStartPtr)

        let segmentStart = UInt(segment.vmaddr)
        return sections.first(where: { section in
            let offset = UInt(section.layout.offset)
            let size = UInt(section.layout.size)
            if offset <= segmentStart + segmentOffset &&
                segmentStart + segmentOffset < offset + size {
                return true
            } else {
                return false
            }
        })
    }

    public func section64(in machO: MachOFile) -> Section64? {
        guard let segment = segment64(in: machO) else { return nil }
        let sections = segment.sections(in: machO)

        let segmentStart = UInt(segment.fileoff)
        return sections.first(where: { section in
            let offset = UInt(section.layout.offset)
            let size = UInt(section.layout.size)
            if offset <= segmentStart + segmentOffset &&
                segmentStart + segmentOffset < offset + size {
                return true
            } else {
                return false
            }
        })
    }

    public func section32(in machO: MachOFile) -> Section? {
        guard let segment = segment32(in: machO) else { return nil  }
        let sections = segment.sections(in: machO)

        let segmentStart = UInt(segment.fileoff)
        return sections.first(where: { section in
            let offset = UInt(section.layout.offset)
            let size = UInt(section.layout.size)
            if offset <= segmentStart + segmentOffset &&
                segmentStart + segmentOffset < offset + size {
                return true
            } else {
                return false
            }
        })
    }
}

extension Rebase {
    public func address(in machO: MachOImage) -> UInt? {
        if machO.is64Bit, let segment = segment64(in: machO) {
            return UInt(segment.vmaddr) + segmentOffset
        } else if let segment = segment32(in: machO) {
            return UInt(segment.vmaddr) + segmentOffset
        }
        return nil
    }

    public func address(in machO: MachOFile) -> UInt? {
        if machO.is64Bit, let segment = segment64(in: machO) {
            return UInt(segment.vmaddr) + segmentOffset
        } else if let segment = segment32(in: machO) {
            return UInt(segment.vmaddr) + segmentOffset
        }
        return nil
    }
}
