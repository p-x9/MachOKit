//
//  _DyldCacheFileRepresentable.swift
//  MachOKit
//
//  Created by p-x9 on 2025/07/19
//
//

import Foundation
#if compiler(>=6.0) || (compiler(>=5.10) && hasFeature(AccessLevelOnImport))
internal import FileIO
internal import FileIOBinary
#else
@_implementationOnly import FileIO
@_implementationOnly import FileIOBinary
#endif

internal protocol _DyldCacheFileRepresentable: DyldCacheRepresentable
where MappingInfos == [DyldCacheMappingInfo],
      MappingAndSlideInfos == [DyldCacheMappingAndSlideInfo],
      DylibsTrie == DataTrieTree<DylibsTrieNodeContent>,
      ProgramsTrie == DataTrieTree<ProgramsTrieNodeContent>
{
    associatedtype File: MemoryMappedFileIOProtocol
    var fileHandle: File { get }

    func machOFiles() -> AnySequence<MachOFile>
}

extension _DyldCacheFileRepresentable {
    /// Unslid VM address from which cache-wide offsets are measured.
    var mainCacheUnslidLoadAddress: UInt64? {
        let mainHeader = mainCacheHeader
        if mainHeader.hasProperty(\.sharedRegionStart) {
            return mainHeader.sharedRegionStart
        }

        // A cache without sharedRegionStart is a single file, so its first
        // mapping starts at the unslid base address of the main cache.
        return mappingInfos?.first?.address
    }
}

extension _DyldCacheFileRepresentable {
    @inline(__always)
    public func mappingInfo(for address: UInt64) -> DyldCacheMappingInfo? {
        guard let mappings = mappingInfos else { return nil }
        for mapping in mappings {
            let start = mapping.address
            if start <= address,
               address - start < mapping.size {
                return mapping
            }
        }
        return nil
    }

    @inline(__always)
    public func mappingInfo(
        forFileOffset offset: UInt64
    ) -> DyldCacheMappingInfo? {
        guard let mappings = mappingInfos else { return nil }
        for mapping in mappings {
            let start = mapping.fileOffset
            if start <= offset,
               offset - start < mapping.size {
                return mapping
            }
        }
        return nil
    }

    @inline(__always)
    public func mappingAndSlideInfo(
        for address: UInt64
    ) -> DyldCacheMappingAndSlideInfo? {
        guard let mappings = mappingAndSlideInfos else { return nil }
        for mapping in mappings {
            let start = mapping.address
            if start <= address,
               address - start < mapping.size {
                return mapping
            }
        }
        return nil
    }

    @inline(__always)
    public func mappingAndSlideInfo(
        forFileOffset offset: UInt64
    ) -> DyldCacheMappingAndSlideInfo? {
        guard let mappings = mappingAndSlideInfos else { return nil }
        for mapping in mappings {
            let start = mapping.fileOffset
            if start <= offset,
               offset - start < mapping.size {
                return mapping
            }
        }
        return nil
    }
}

extension _DyldCacheFileRepresentable {
    func _resolveRebase(
        at offset: UInt64,
        skipsZeroValue: Bool
    ) -> UInt64? {
        guard let mapping = mappingAndSlideInfo(forFileOffset: offset) else { return nil }

        let version: DyldCacheSlideInfo.Version
        if mapping.slideInfoFileOffset == 0 {
            version = .none
        } else {
            guard let storedVersion = mapping._slideInfoVersion(in: self) else { return nil }
            version = storedVersion
        }

        let slideInfo: DyldCacheSlideInfo?
        if version == .none {
            slideInfo = nil
        } else {
            guard let info = mapping._slideInfo(version: version, in: self) else { return nil }
            slideInfo = info
        }
        let bytesInMapping = mapping.size - (offset - mapping.fileOffset)

        let reads64BitPointer: Bool
        switch slideInfo {
        case nil, .v1, .v2:
            reads64BitPointer = cpu.is64Bit
        case .v3, .v5:
            reads64BitPointer = true
        case .v4:
            reads64BitPointer = false
        }
        let pointerSize = reads64BitPointer ? MemoryLayout<UInt64>.size : MemoryLayout<UInt32>.size
        guard bytesInMapping >= UInt64(pointerSize),
              let fileOffset = Int(exactly: offset),
              let region = try? fileHandle.unsafeRegion(at: fileOffset),
              region.count >= pointerSize else {
            return nil
        }
        let rawValue = reads64BitPointer
            ? region.pointer.loadUnaligned(as: UInt64.self)
            : UInt64(region.pointer.loadUnaligned(as: UInt32.self))
        guard !skipsZeroValue || rawValue != 0 else { return nil }

        let runtimeOffset: UInt64
        let onDiskDylibChainedPointerBaseAddress: UInt64
        switch slideInfo {
        case nil, .v1:
            return rawValue

        case let .v2(slideInfo):
            runtimeOffset = rawValue & ~slideInfo.delta_mask
            // A null pointer can still encode the delta to the next entry.
            if runtimeOffset == 0 { return skipsZeroValue ? nil : 0 }
            onDiskDylibChainedPointerBaseAddress = slideInfo.value_add

        case .v3:
            guard let unslidLoadAddress = mainCacheUnslidLoadAddress else { return nil }
            let _fixup = DyldChainedFixupPointerInfo.ARM64E(rawValue: rawValue)
            let fixup: DyldChainedFixupPointerInfo = .arm64e(_fixup)
            let pointer: DyldChainedFixupPointer = .init(
                offset: fileOffset,
                fixupInfo: fixup
            )
            guard let _runtimeOffset = pointer.rebaseTargetRuntimeOffset(
                for: self,
                preferedLoadAddress: unslidLoadAddress
            ) else { return nil }
            runtimeOffset = _runtimeOffset
            onDiskDylibChainedPointerBaseAddress = unslidLoadAddress

        case let .v4(slideInfo):
            runtimeOffset = rawValue & ~slideInfo.delta_mask
            if runtimeOffset == 0 { return skipsZeroValue ? nil : 0 }
            // v4 chains can also carry small positive and negative integers.
            // https://github.com/apple-oss-distributions/dyld/blob/4b6558a50e2ec117273396599cee84317da12375/dyld3/SharedCacheRuntime.cpp#L139-L163
            guard runtimeOffset & 0xFFFF_8000 != 0,
                  runtimeOffset & 0x3FFF_8000 != 0x3FFF_8000 else {
                return nil
            }
            onDiskDylibChainedPointerBaseAddress = slideInfo.value_add

        case .v5:
            guard let unslidLoadAddress = mainCacheUnslidLoadAddress else { return nil }
            let _fixup = DyldChainedFixupPointerInfo.ARM64ESharedCache(
                rawValue: rawValue
            )
            let fixup: DyldChainedFixupPointerInfo = .arm64e_shared_cache(_fixup)
            let pointer: DyldChainedFixupPointer = .init(
                offset: fileOffset,
                fixupInfo: fixup
            )
            guard let _runtimeOffset = pointer.rebaseTargetRuntimeOffset(
                for: self,
                preferedLoadAddress: unslidLoadAddress
            ) else { return nil }
            runtimeOffset = _runtimeOffset
            onDiskDylibChainedPointerBaseAddress = unslidLoadAddress
        }

        let (address, overflow) = runtimeOffset.addingReportingOverflow(onDiskDylibChainedPointerBaseAddress)
        return overflow ? nil : address
    }
}

extension _DyldCacheFileRepresentable {
    public var dylibsTrie: DylibsTrie? {
        guard mainCacheHeader.dylibsTrieAddr > 0,
              mainCacheHeader.hasProperty(\.dylibsTrieSize) else {
            return nil
        }
        guard let offset = fileOffset(of: mainCacheHeader.dylibsTrieAddr) else {
            return nil
        }
        let size = mainCacheHeader.dylibsTrieSize

        return DataTrieTree<DylibsTrieNodeContent>(
            data: try! fileHandle.readData(
                offset: numericCast(offset),
                length: numericCast(size)
            )
        )
    }
}

extension _DyldCacheFileRepresentable {
    public var programsTrie: ProgramsTrie? {
        guard mainCacheHeader.programTrieAddr > 0,
              mainCacheHeader.hasProperty(\.programTrieSize) else {
            return nil
        }
        guard let offset = fileOffset(of: mainCacheHeader.programTrieAddr) else {
            return nil
        }
        let size = mainCacheHeader.programTrieSize

        return ProgramsTrie(
            data: try! fileHandle.readData(
                offset: numericCast(offset),
                length: numericCast(size)
            )
        )
    }

    public func prebuiltLoaderSet(for programOffset: ProgramOffset) -> PrebuiltLoaderSet? {
        guard mainCacheHeader.programsPBLSetPoolAddr > 0,
              mainCacheHeader.hasProperty(\.programsPBLSetPoolSize) else {
            return nil
        }
        let address: Int = numericCast(mainCacheHeader.programsPBLSetPoolAddr) + numericCast(programOffset.offset)
        guard let offset = fileOffset(of: numericCast(address)) else {
            return nil
        }
        let layout: prebuilt_loader_set = fileHandle.read(
            offset: offset
        )
        return .init(layout: layout, address: address)
    }
}

extension _DyldCacheFileRepresentable {
    public var dylibsPrebuiltLoaderSet: PrebuiltLoaderSet? {
        guard mainCacheHeader.dylibsPBLSetAddr > 0,
              mainCacheHeader.hasProperty(\.dylibsPBLSetAddr) else {
            return nil
        }
        let address: Int = numericCast(mainCacheHeader.dylibsPBLSetAddr)
        guard let offset = fileOffset(of: numericCast(address)) else {
            return nil
        }
        let layout: prebuilt_loader_set = fileHandle.read(
            offset: offset
        )
        return .init(layout: layout, address: address)
    }
}

extension _DyldCacheFileRepresentable {
    public var objcOptimization: ObjCOptimization? {
        guard mainCacheHeader.objcOptsOffset > 0,
              mainCacheHeader.hasProperty(\.objcOptsSize) else {
            return nil
        }
        guard let baseAddress = mainCacheUnslidLoadAddress else { return nil }
        guard let offset = fileOffset(
            of: baseAddress + numericCast(mainCacheHeader.objcOptsOffset)
        ) else {
            return nil
        }
        return fileHandle.read(offset: offset)
    }

    public var oldObjcOptimization: OldObjCOptimization? {
        guard let libobjc = machOFiles().first(where: {
            $0.imagePath == "/usr/lib/libobjc.A.dylib"
        }) else { return nil }

        let __objc_opt_ro: any SectionProtocol

        if libobjc.is64Bit {
            guard let _text = libobjc.loadCommands.text64,
                  let section = _text.sections(in: libobjc).first(where: {
                      $0.sectionName == "__objc_opt_ro"
                  }) else {
                return nil
            }
            __objc_opt_ro = section
        } else {
            guard let _text = libobjc.loadCommands.text,
                  let section = _text.sections(in: libobjc).first(where: {
                      $0.sectionName == "__objc_opt_ro"
                  }) else {
                return nil
            }
            __objc_opt_ro = section
        }

        return .load(
            from: numericCast(__objc_opt_ro.address),
            in: libobjc
        )
    }

    public var swiftOptimization: SwiftOptimization? {
        guard mainCacheHeader.swiftOptsOffset > 0,
              mainCacheHeader.hasProperty(\.swiftOptsSize) else {
            return nil
        }
        guard let baseAddress = mainCacheUnslidLoadAddress else { return nil }
        guard let offset = fileOffset(
            of: baseAddress + numericCast(mainCacheHeader.swiftOptsOffset)
        ) else {
            return nil
        }
        return fileHandle.read(offset: offset)
    }

    public var tproMappings: DataSequence<DyldCacheTproMappingInfo>? {
        guard mainCacheHeader.tproMappingsOffset > 0,
              mainCacheHeader.hasProperty(\.tproMappingsCount) else {
            return nil
        }
        guard let baseAddress = mainCacheUnslidLoadAddress else { return nil }
        guard let offset = fileOffset(
            of: baseAddress + numericCast(mainCacheHeader.tproMappingsOffset)
        ) else {
            return nil
        }
        return fileHandle.readDataSequence(
            offset: offset,
            numberOfElements: numericCast(mainCacheHeader.tproMappingsCount)
        )
    }

    public var functionVariantInfo: DyldCacheFunctionVariantInfo? {
        guard mainCacheHeader.functionVariantInfoAddr > 0,
              mainCacheHeader.hasProperty(\.functionVariantInfoSize) else {
            return nil
        }
        let address: Int = numericCast(mainCacheHeader.functionVariantInfoAddr)
        guard let offset = fileOffset(of: numericCast(address)) else {
            return nil
        }
        let layout: dyld_cache_function_variant_info = fileHandle.read(
            offset: offset
        )
        return .init(layout: layout, address: address)
    }

    public var prewarmingData: DyldCachePrewarming? {
        guard mainCacheHeader.prewarmingDataOffset > 0,
              mainCacheHeader.hasProperty(\.prewarmingDataSize) else {
            return nil
        }
        guard let baseAddress = mainCacheUnslidLoadAddress else { return nil }
        guard let fileOffset = fileOffset(
            of: baseAddress + numericCast(mainCacheHeader.prewarmingDataOffset)
        ) else {
            return nil
        }
        let layout: dyld_prewarming_header = fileHandle.read(
            offset: fileOffset
        )
        return .init(
            layout: layout,
            offset: numericCast(mainCacheHeader.prewarmingDataOffset)
        )
    }
}
