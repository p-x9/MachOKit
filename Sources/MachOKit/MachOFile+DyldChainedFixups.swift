//
//  MachOFile+DyldChainedFixups.swift
//
//
//  Created by p-x9 on 2024/01/11.
//
//

import Foundation
#if compiler(>=6.0) || (compiler(>=5.10) && hasFeature(AccessLevelOnImport))
internal import FileIO
#else
@_implementationOnly import FileIO
#endif
import MachOKitC

extension MachOFile {
    public struct DyldChainedFixups {
        typealias FileSlice = File.FileSlice

        let fileSlice: FileSlice
        let isSwapped: Bool
    }
}

extension MachOFile.DyldChainedFixups: DyldChainedFixupsProtocol {
    private var payload: DyldChainedFixupsPayload {
        .init(bytes: .init(start: fileSlice.ptr, count: fileSlice.size), isSwapped: isSwapped)
    }

    public var header: DyldChainedFixupsHeader? { payload.header }
    public var startsInImage: DyldChainedStartsInImage? { payload.startsInImage }
    public var imports: [DyldChainedImport] { payload.imports }

    public func startsInSegments(
        of startsInImage: DyldChainedStartsInImage?
    ) -> [DyldChainedStartsInSegment] {
        payload.startsInSegments(of: startsInImage)
    }

    public func pages(of startsInSegment: DyldChainedStartsInSegment?) -> [DyldChainedPage] {
        payload.pages(of: startsInSegment)
    }

    public func symbolName(for nameOffset: Int) -> String? {
        payload.symbolName(for: nameOffset)
    }
}

extension MachOFile.DyldChainedFixups {
    // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOLayout.cpp#L709-L739
    // xcrun dyld_info -fixup_chain_details "Path to Binary"
    // xcrun dyld_info -fixups "Path to Binary"
    public func pointers(
        of startsInSegment: DyldChainedStartsInSegment,
        in machO: MachOFile
    ) -> [DyldChainedFixupPointer] {
        let pages = pages(of: startsInSegment)
        guard !pages.isEmpty,
              let command = machO.segments.element(at: startsInSegment.segmentIndex),
              let pagesFileSlice = pagesFileSlice(of: startsInSegment, command: command, in: machO) else {
            return []
        }

        var pointers: [DyldChainedFixupPointer] = []
        for page in pages {
            for start in payload.chainStarts(for: page, in: startsInSegment) {
                let chainOffset = page.index * Int(startsInSegment.page_size) + Int(start)
                walkChain(offset: chainOffset, pagesFileSlice: pagesFileSlice, of: startsInSegment, pointers: &pointers)
            }
        }

        return pointers
    }

    private func pagesFileSlice(
        of segment: DyldChainedStartsInSegment,
        command: any SegmentCommandProtocol,
        in machO: MachOFile
    ) -> FileSlice? {
        let pageBytes = UInt64(segment.page_count) * UInt64(segment.page_size)
        guard Int(exactly: segment.segment_offset) != nil,
              Int(exactly: pageBytes) != nil, pageBytes > 0 else { return nil }

        if machO.isLoadedFromDyldCache {
            guard let vmRange = command.fileBackedVirtualMemoryRange, !vmRange.isEmpty else { return nil }
            return try? machO.cache?.fileSlice(
                atUnslidAddress: vmRange.lowerBound,
                maximumLength: min(pageBytes, vmRange.upperBound - vmRange.lowerBound)
            )
        }

        // The chain's segment_offset is a VM offset. Raw bytes start at LC_SEGMENT.fileoff.
        guard let fileRange = command.fileRange, !fileRange.isEmpty,
              let headerOffset = UInt64(exactly: machO.headerStartOffset) else { return nil }
        let (offset, overflow) = headerOffset.addingReportingOverflow(fileRange.lowerBound)
        let file = machO.fileHandle
        guard !overflow, let offset = Int(exactly: offset), offset < file.size else {
            return nil
        }
        let available = min(pageBytes, fileRange.upperBound - fileRange.lowerBound, UInt64(file.size - offset))
        return try? file.fileSlice(offset: offset, length: Int(available))
    }

    private func walkChain(
        offset: Int,
        pagesFileSlice: FileSlice,
        of startsInSegment: DyldChainedStartsInSegment,
        pointers: inout [DyldChainedFixupPointer]
    ) {
        guard let pointerFormat = startsInSegment.pointerFormat else {
            return
        }
        let pageSize = Int(startsInSegment.page_size)
        let pageStart = offset / pageSize * pageSize
        let width = pointerFormat.is64Bit ? 8 : 4
        _ = DyldChainedFixupPointer.walkChain(
            startOffset: offset,
            pointerOffsetBias: numericCast(startsInSegment.segment_offset),
            pointerFormat: pointerFormat,
            pointers: &pointers
        ) { offset in
            guard offset - pageStart <= pageSize - width else { return nil }
            return _fixupInfo(
                at: offset,
                in: pagesFileSlice,
                pointerFormat: pointerFormat
            )
        }
    }
}

extension MachOFile.DyldChainedFixups {
    /// A position at which to look up a fixup.
    private enum FixupLocation {
        /// File offset relative to the Mach-O header.
        case fileOffset(UInt64)
        /// Unslid VM address.
        case unslidAddress(UInt64)

        /// Offset of this location from the start of `segment`,
        /// or `nil` if `segment` does not contain it.
        func offset(in segment: some SegmentCommandProtocol) -> UInt64? {
            switch self {
            case let .fileOffset(fileOffset):
                guard let range = segment.fileRange, range.contains(fileOffset) else { return nil }
                return fileOffset - range.lowerBound
            case let .unslidAddress(address):
                guard let range = segment.fileBackedVirtualMemoryRange, range.contains(address) else { return nil }
                return address - range.lowerBound
            }
        }
    }

    /// Finds the fixup at a VM offset relative to the image's preferred load address.
    public func pointer(for vmOffset: UInt64, in machO: MachOFile) -> DyldChainedFixupPointer? {
        pointer(for: vmOffset, in: machO, skippingZeroValue: false)
    }

    /// Finds the fixup at an unslid VM address.
    public func pointer(forUnslidAddress address: UInt64, in machO: MachOFile) -> DyldChainedFixupPointer? {
        pointer(forUnslidAddress: address, in: machO, skippingZeroValue: false)
    }

    /// Finds the fixup at a file offset relative to the Mach-O header.
    /// For a cached image, the offset is relative to the start of its owning cache file.
    public func pointer(forFileOffset fileOffset: UInt64, in machO: MachOFile) -> DyldChainedFixupPointer? {
        pointer(forFileOffset: fileOffset, in: machO, skippingZeroValue: false)
    }

    private func pointer(
        forUnslidAddress address: UInt64,
        in machO: MachOFile,
        skippingZeroValue: Bool
    ) -> DyldChainedFixupPointer? {
        guard let fixup = pointer(
            at: .unslidAddress(address),
            in: machO,
            skippingZeroValue: skippingZeroValue
        ) else { return nil }

        if let baseAddress = machO.preferredLoadAddress {
            guard address >= baseAddress, address - baseAddress == fixup.offset else { return nil }
        }
        return fixup
    }

    private func pointer(
        for vmOffset: UInt64,
        in machO: MachOFile,
        skippingZeroValue: Bool
    ) -> DyldChainedFixupPointer? {
        guard let startsInSegment = startsInSegments(of: startsInImage)
            .first(where: {
                let segmentSize = UInt64($0.page_size) * UInt64($0.page_count)
                return $0.segment_offset <= vmOffset && vmOffset - $0.segment_offset < segmentSize
            }), let command = machO.segments.element(at: startsInSegment.segmentIndex) else {
            return nil
        }
        return pointer(
            forSegmentOffset: vmOffset - startsInSegment.segment_offset,
            in: startsInSegment,
            command: command,
            machO: machO,
            skippingZeroValue: skippingZeroValue
        )
    }

    func pointer(
        forFileOffset fileOffset: UInt64,
        in machO: MachOFile,
        skippingZeroValue: Bool
    ) -> DyldChainedFixupPointer? {
        if machO.isLoadedFromDyldCache {
            guard let cache = machO.cache,
                  fileOffset < UInt64(cache.fileHandle.size),
                  let address = cache.address(of: fileOffset) else {
                return nil
            }
            return pointer(forUnslidAddress: address, in: machO, skippingZeroValue: skippingZeroValue)
        }

        return pointer(
            at: .fileOffset(fileOffset),
            in: machO,
            skippingZeroValue: skippingZeroValue
        )
    }

    private func pointer(
        at location: FixupLocation,
        in machO: MachOFile,
        skippingZeroValue: Bool
    ) -> DyldChainedFixupPointer? {
        let starts = startsInSegments(of: startsInImage)
        guard !starts.isEmpty else { return nil }
        // Walk the segment commands directly instead of `machO.segments`,
        // which boxes every segment into an existential.
        let loadCommands = machO.loadCommands
        if machO.is64Bit {
            return pointer(
                at: location,
                in: loadCommands._uncheckedInfos(.segment64, as: SegmentCommand64.self),
                starts: starts,
                machO: machO,
                skippingZeroValue: skippingZeroValue
            )
        }
        return pointer(
            at: location,
            in: loadCommands._uncheckedInfos(.segment, as: SegmentCommand.self),
            starts: starts,
            machO: machO,
            skippingZeroValue: skippingZeroValue
        )
    }

    private func pointer<Segments: Sequence>(
        at location: FixupLocation,
        in segments: Segments,
        starts: [DyldChainedStartsInSegment],
        machO: MachOFile,
        skippingZeroValue: Bool
    ) -> DyldChainedFixupPointer? where Segments.Element: SegmentCommandProtocol {
        for (index, command) in segments.enumerated() {
            guard let offset = location.offset(in: command),
                  let segment = starts.first(where: { $0.segmentIndex == index && $0.page_count > 0 }) else {
                continue
            }
            return pointer(
                forSegmentOffset: offset,
                in: segment,
                command: command,
                machO: machO,
                skippingZeroValue: skippingZeroValue
            )
        }
        return nil
    }

    private func pointer(
        forSegmentOffset offset: UInt64,
        in startsInSegment: DyldChainedStartsInSegment,
        command: any SegmentCommandProtocol,
        machO: MachOFile,
        skippingZeroValue: Bool
    ) -> DyldChainedFixupPointer? {
        let pageSize = Int(startsInSegment.page_size)
        guard pageSize > 0, let targetSegmentOffset = Int(exactly: offset) else {
            return nil
        }
        let pageIndex = targetSegmentOffset / pageSize
        guard let page = payload.page(at: pageIndex, of: startsInSegment),
              !page.isNone,
              let pagesFileSlice = pagesFileSlice(of: startsInSegment, command: command, in: machO) else {
            return nil
        }

        for start in payload.chainStarts(for: page, in: startsInSegment) {
            let chainOffset = pageIndex * pageSize + Int(start)
            if let pointer = walkChainAndFindPointer(
                for: targetSegmentOffset,
                chainOffset: chainOffset,
                pagesFileSlice: pagesFileSlice,
                of: startsInSegment,
                skippingZeroValue: skippingZeroValue
            ) {
                return pointer
            }
        }

        return nil
    }

    private func walkChainAndFindPointer(
        for targetSegmentOffset: Int,
        chainOffset: Int,
        pagesFileSlice: FileSlice,
        of startsInSegment: DyldChainedStartsInSegment,
        skippingZeroValue: Bool
    ) -> DyldChainedFixupPointer? {
        guard let pointerFormat = startsInSegment.pointerFormat else {
            return nil
        }
        var chainOffset = chainOffset

        let pageSize = Int(startsInSegment.page_size)
        let pageStart = chainOffset / pageSize * pageSize
        let width = pointerFormat.is64Bit ? 8 : 4
        let stride = pointerFormat.stride
        while chainOffset <= targetSegmentOffset {
            guard chainOffset - pageStart <= pageSize - width else { return nil }

            if chainOffset == targetSegmentOffset {
                guard let fixupInfo = _fixupInfo(
                    at: chainOffset,
                    in: pagesFileSlice,
                    pointerFormat: pointerFormat,
                    skippingZeroValue: skippingZeroValue
                ) else {
                    return nil
                }
                let (pointerOffset, overflow) = Int(startsInSegment.segment_offset)
                    .addingReportingOverflow(chainOffset)
                guard !overflow else { return nil }
                return DyldChainedFixupPointer(
                    offset: pointerOffset,
                    fixupInfo: fixupInfo
                )
            }

            // Pointers before the target only need `next` to move along the chain.
            let rawValue: UInt64
            if width == 8 {
                guard let value = try? pagesFileSlice.read(offset: chainOffset, as: UInt64.self) else { return nil }
                rawValue = value
            } else {
                guard let value = try? pagesFileSlice.read(offset: chainOffset, as: UInt32.self) else { return nil }
                rawValue = UInt64(value)
            }
            let next = DyldChainedFixupPointerInfo.next(ofRawValue: rawValue, pointerFormat: pointerFormat)
            let (nextOffset, overflow) = chainOffset.addingReportingOverflow(next * stride)
            guard !overflow, nextOffset > chainOffset else { return nil }
            chainOffset = nextOffset
        }

        return nil
    }
}

extension MachOFile.DyldChainedFixups {
    @inline(__always)
    private func _fixupInfo(
        at offset: Int,
        in pagesFileSlice: FileSlice,
        pointerFormat: DyldChainedFixupPointerFormat,
        skippingZeroValue: Bool = false
    ) -> DyldChainedFixupPointerInfo? {
        if pointerFormat.is64Bit {
            guard let rawValue = try? pagesFileSlice.read(offset: offset, as: UInt64.self),
                  !skippingZeroValue || rawValue != 0 else {
                return nil
            }
            return .init(rawValue: rawValue, pointerFormat: pointerFormat)
        } else {
            guard let rawValue = try? pagesFileSlice.read(offset: offset, as: UInt32.self),
                  !skippingZeroValue || rawValue != 0 else {
                return nil
            }
            return .init(rawValue: rawValue, pointerFormat: pointerFormat)
        }
    }
}
