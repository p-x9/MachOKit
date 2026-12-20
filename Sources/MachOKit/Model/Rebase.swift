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
    /// The number of bytes at the location that the rebase slides.
    ///
    /// Opcode-based `.pointer` rebases use the image's pointer width. Classic
    /// local relocations can mix widths, as in x86_64 kernel collections.
    /// `.text_absolute32` and `.text_pcrel32` are always 4 bytes.
    public let size: Int

    /// Creates a rebase with its type, segment location, and pointer width.
    ///
    /// - Parameter is64BitPointer: Whether a `.pointer` rebase targets a 64-bit slot.
    ///   Ignored for `.text_absolute32` and `.text_pcrel32`, which are always 32-bit.
    public init(
        type: RebaseType,
        segmentIndex: Int,
        segmentOffset: UInt,
        is64BitPointer: Bool
    ) {
        self.type = type
        self.segmentIndex = segmentIndex
        self.segmentOffset = segmentOffset
        self.size = (type == .pointer && is64BitPointer) ? 8 : 4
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
    /// Unslid virtual memory address of the location: the segment's
    /// `vmaddr` plus ``segmentOffset``, or `nil` if the segment is missing
    /// or the sum overflows.
    public func address(in machO: MachOImage) -> UInt64? {
        if machO.is64Bit, let segment = segment64(in: machO) {
            return segment.unslidAddress(atOffset: UInt64(segmentOffset))
        } else if let segment = segment32(in: machO) {
            return segment.unslidAddress(atOffset: UInt64(segmentOffset))
        }
        return nil
    }

    /// Unslid virtual memory address of the location: the segment's
    /// `vmaddr` plus ``segmentOffset``, or `nil` if the segment is missing
    /// or the sum overflows.
    public func address(in machO: MachOFile) -> UInt64? {
        if machO.is64Bit, let segment = segment64(in: machO) {
            return segment.unslidAddress(atOffset: UInt64(segmentOffset))
        } else if let segment = segment32(in: machO) {
            return segment.unslidAddress(atOffset: UInt64(segmentOffset))
        }
        return nil
    }
}
