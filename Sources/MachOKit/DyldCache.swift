//
//  DyldCache.swift
//
//
//  Created by p-x9 on 2024/01/13.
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

/// `DyldCache` represents a single dyld shared cache file.
///
/// It provides access to Mach-O binaries and metadata contained in a dyld shared cache,
/// enabling parsing of load commands, symbol tables, mappings, and other information.
///
/// This class is intended to work with a single cache file. For handling multiple subcaches
/// as one logical cache, see ``FullDyldCache``.
///
/// - Note: `DyldCache` automatically verifies the file's magic header and CPU type
///   when initialized.
///
/// - SeeAlso: ``DyldCacheRepresentable``, ``FullDyldCache``

public class DyldCache: DyldCacheRepresentable, _DyldCacheFileRepresentable {
    typealias File = MemoryMappedFile

    /// URL of loaded dyld cache file
    public let url: URL
    let fileHandle: File
    let _fileHandleIdentity: FileHandleIdentityBox

    // Retain the cache to which `self` belongs
    internal var _fullCache: FullDyldCache?
    // Retain the main cache
    private var _mainCache: DyldCache?
    // Retain the symbol cache
    internal var _symbolCache: DyldCache?
    private var _mappingInfos: [DyldCacheMappingInfo]?
    private var _mappingAndSlideInfos: [DyldCacheMappingAndSlideInfo]?

    public var headerSize: Int {
        header.actualSize
    }

    /// Header for dyld cache
    public let header: DyldCacheHeader

    /// Target CPU info.
    ///
    /// It is read from the header's architecture fields when present,
    /// otherwise it is recovered from the header magic.
    public let cpu: CPU

    private var _mainCacheHeader: DyldCacheHeader?

    /// Header for main dyld cache
    /// When this dyld cache is a subcache, represent the header of the main cache
    ///
    /// Some properties are only set for the main cache header
    /// https://github.com/apple-oss-distributions/dyld/blob/d552c40cd1de105f0ec95008e0e0c0972de43456/cache_builder/SubCache.cpp#L1353
    public var mainCacheHeader: DyldCacheHeader {
        _mainCacheHeader ?? header
    }

    /// Load dyld cache.
    /// - Parameter url: url for dyld cache
    /// - Important: Use ``init(subcacheUrl:mainCacheHeader:)`` to load sub cache
    public init(url: URL) throws {
        self.url = url
        let fileHandle = try File.open(
            url: url,
            isWritable: false
        )
        self.fileHandle = fileHandle
        self._fileHandleIdentity = FileHandleIdentityStore.identity(
            for: fileHandle
        )

        // read header
        self.header = try fileHandle.read(
            offset: 0
        )

        // check magic of header
        guard header.magic.starts(with: "dyld_") else {
            throw MachOKitError.invalidMagic
        }

        guard let cpu = header._resolvedCPU else {
            throw MachOKitError.invalidCpuType
        }
        self.cpu = cpu
    }

    /// Load sub dyld cache
    /// - Parameters:
    ///   - subcacheUrl: url for dyld cache
    ///   - mainCacheHeader: header of main dyld cache
    public convenience init(
        subcacheUrl: URL,
        mainCacheHeader: DyldCacheHeader
    ) throws {
        try self.init(url: subcacheUrl)
        self._mainCacheHeader = mainCacheHeader
    }

    /// Load sub dyld cache
    /// - Parameters:
    ///   - subcacheUrl: url for dyld cache
    ///   - mainCache: main dyld cache
    public convenience init(
        subcacheUrl: URL,
        mainCache: DyldCache
    ) throws {
        try self.init(url: subcacheUrl)
        self._mainCache = mainCache
        self._mainCacheHeader = mainCache.header
    }

    internal init(
        unsafeFileHandle fileHandle: File,
        url: URL,
        cpu: CPU,
        header: DyldCacheHeader? = nil,
        mainCache: DyldCache? = nil,
        mainCacheHeader: DyldCacheHeader? = nil
    ) {
        self.fileHandle = fileHandle
        self._fileHandleIdentity = FileHandleIdentityStore.identity(
            for: fileHandle
        )
        self.url = url
        self.header = header ?? (
            try! fileHandle.read(
                offset: 0
            )
        )
        self.cpu = cpu
        self._mainCache = mainCache
        self._mainCacheHeader = mainCache?.header ?? mainCacheHeader
    }
}

extension DyldCache {
    public var mainCache: DyldCache? {
        if let _mainCache { return _mainCache }
        if let _fullCache {
            if _fullCache.url == url { return self }
            let mainCache = _fullCache.mainCache
            _mainCache = mainCache
            return mainCache
        }
        if url.lastPathComponent.contains(".") {
            let url = url
                .deletingPathExtension()
                .deletingPathExtension()
            _mainCache = try? .init(url: url)
            _mainCache?._fullCache = _fullCache
            return _mainCache
        } else {
            return self
        }
    }

    public var fullCache: FullDyldCache? {
        if let _fullCache { return _fullCache }
        let url = url
            .deletingPathExtension()
            .deletingPathExtension()
        _fullCache = try? .init(url: url)
        return _fullCache
    }
}

extension DyldCache {
    /// The cached `FullDyldCache`, if one is already associated with this cache.
    ///
    /// Unlike ``fullCache``, this property does not lazily create or load a full cache.
    @_spi(Support)
    public var _cachedFullCache: FullDyldCache? {
        _fullCache
    }
}

extension DyldCache {
    /// Sequence of mapping infos
    public var mappingInfos: [DyldCacheMappingInfo]? {
        guard header.mappingCount > 0 else { return nil }
        if let _mappingInfos { return _mappingInfos }
        let mappingInfos: DataSequence<DyldCacheMappingInfo> = fileHandle.readDataSequence(
            offset: numericCast(header.mappingOffset),
            numberOfElements: numericCast(header.mappingCount)
        )
        let _mappingInfos = Array(mappingInfos)
        self._mappingInfos = _mappingInfos
        return _mappingInfos
    }

    /// Sequence of mapping and slide infos.
    ///
    /// For legacy caches, this derives the records from the mapping table and
    /// attaches the header's slide info to the second mapping (the DATA region).
    public var mappingAndSlideInfos: [DyldCacheMappingAndSlideInfo]? {
        if let _mappingAndSlideInfos { return _mappingAndSlideInfos }
        let mappings: [DyldCacheMappingAndSlideInfo]?
        if header.hasProperty(\.mappingWithSlideOffset) {
            mappings = readMappingAndSlideInfos()
        } else {
            mappings = legacyMappingAndSlideInfos()
        }
        _mappingAndSlideInfos = mappings
        return mappings
    }

    private func readMappingAndSlideInfos() -> [DyldCacheMappingAndSlideInfo]? {
        guard header.hasProperty(\.mappingWithSlideCount),
              header.mappingWithSlideCount > 0 else {
            return nil
        }
        let mappingAndSlideInfos: DataSequence<DyldCacheMappingAndSlideInfo> = fileHandle.readDataSequence(
            offset: numericCast(header.mappingWithSlideOffset),
            numberOfElements: numericCast(header.mappingWithSlideCount)
        )
        return Array(mappingAndSlideInfos)
    }

    private func legacyMappingAndSlideInfos() -> [DyldCacheMappingAndSlideInfo]? {
        guard let mappingInfos else { return nil }
        let hasSlideInfo = header.hasProperty(\.slideInfoSizeUnused)
            && header.slideInfoOffsetUnused > 0 && header.slideInfoSizeUnused > 0

        return mappingInfos.enumerated().map { index, mapping in
            var layout = DyldCacheMappingAndSlideInfo.Layout()
            layout.address = mapping.address
            layout.size = mapping.size
            layout.fileOffset = mapping.fileOffset
            layout.maxProt = mapping.layout.maxProt
            layout.initProt = mapping.layout.initProt
            // Legacy dyld associates the header's slide info with the second mapping.
            // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/DyldSharedCache.cpp#L1870-L1875
            if index == 1, hasSlideInfo {
                layout.slideInfoFileOffset = header.slideInfoOffsetUnused
                layout.slideInfoFileSize = header.slideInfoSizeUnused
            }
            return .init(layout: layout)
        }
    }

    /// Sequence of image infos.
    public var imageInfos: DataSequence<DyldCacheImageInfo>? {
        guard header.imagesCount > 0,
              isInFile(
                offset: numericCast(header.imagesOffset),
                numberOfElements: numericCast(header.imagesCount),
                elementSize: DyldCacheImageInfo.layoutSize
              ) else {
            return nil
        }
        return fileHandle.readDataSequence(
            offset: numericCast(header.imagesOffset),
            numberOfElements: header.imagesCount
        )
    }

    /// Sequence of image text infos.
    public var imageTextInfos: DataSequence<DyldCacheImageTextInfo>? {
        guard header.imagesTextCount > 0,
              header.hasProperty(\.imagesTextCount),
              isInFile(
                offset: header.imagesTextOffset,
                numberOfElements: header.imagesTextCount,
                elementSize: DyldCacheImageTextInfo.layoutSize
              ) else {
            return nil
        }
        return fileHandle.readDataSequence(
            offset: numericCast(header.imagesTextOffset),
            numberOfElements: numericCast(header.imagesTextCount)
        )
    }

    /// Sub cache type
    ///
    /// Check if entry type is `dyld_subcache_entry_v1` or `dyld_subcache_entry`
    public var subCacheEntryType: DyldSubCacheEntryType? {
        guard header.subCacheArrayCount > 0 else {
            return nil
        }
        // https://github.com/apple-oss-distributions/dyld/blob/65bbeed63cec73f313b1d636e63f243964725a9d/common/DyldSharedCache.cpp#L1763
        let hasCacheSuffix = header.hasProperty(\.cacheSubType)
        return hasCacheSuffix ? .general : .v1
    }

    /// Sequence of sub caches
    public var subCaches: SubCaches? {
        guard let subCacheEntryType,
              header.hasProperty(\.subCacheArrayCount) else {
            return nil
        }
        let data = try! fileHandle.readData(
            offset: numericCast(header.subCacheArrayOffset),
            length: DyldSubCacheEntryGeneral.layoutSize * numericCast(header.subCacheArrayCount)
        )
        return .init(
            data: data,
            numberOfSubCaches: numericCast(header.subCacheArrayCount),
            subCacheEntryType: subCacheEntryType
        )
    }

    /// DyldCache containing unmapped local symbols
    public var symbolCache: DyldCache? {
        get throws {
            if let _symbolCache { return _symbolCache }
            guard header.hasProperty(\.symbolFileUUID),
                  header.symbolFileUUID != .zero else {
                return nil
            }
            let suffix = ".symbols"
            let path = url.path + suffix
            let symbolCache: DyldCache = try .init(
                subcacheUrl: .init(fileURLWithPath: path, isDirectory: false),
                mainCacheHeader: mainCacheHeader
            )
            _symbolCache = symbolCache
            return symbolCache
        }
    }

    /// Local symbol info
    public var localSymbolsInfo: DyldCacheLocalSymbolsInfo? {
        guard header.localSymbolsSize > 0,
              header.hasProperty(\.localSymbolsSize) else {
            return nil
        }
        let offset = header.localSymbolsOffset
        return .init(
            layout: fileHandle.read(
                offset: header.localSymbolsOffset
            ),
            offset: numericCast(offset)
        )
    }
}

extension DyldCache {
    /// Sequence of MachO information contained in this cache
    public func machOFiles() -> AnySequence<MachOFile> {
        _machOFiles(mainCache: mainCache)
    }

    /// Sequence of MachO information contained in this cache
    public func _machOFiles(
        mainCache: DyldCache? = nil
    ) -> AnySequence<MachOFile> {
        let effectiveDyldCache: DyldCache
        let imageInfos: DataSequence<DyldCacheImageInfo>

        if let mainCache, let mainCacheImageInfos = mainCache.imageInfos {
            effectiveDyldCache = mainCache
            imageInfos = mainCacheImageInfos
        } else if let currentCacheImageInfos = self.imageInfos {
            effectiveDyldCache = self
            imageInfos = currentCacheImageInfos
        } else {
            return AnySequence([])
        }

        let machOFiles = imageInfos
            .lazy
            .compactMap { info in
                guard let fileOffset = self.fileOffset(of: info.address),
                      let imagePath = info.path(in: effectiveDyldCache) else {
                    return nil
                }
                return (imagePath, fileOffset)
            }
            .compactMap { (imagePath: String, fileOffset: UInt64) -> MachOFile? in
                try? MachOFile(
                    url: self.url,
                    imagePath: imagePath,
                    headerStartOffsetInCache: numericCast(fileOffset),
                    cache: self
                )
            }

        return AnySequence(machOFiles)
    }

    public var dyld: MachOFile? {
        guard let offset = fileOffset(of: mainCacheHeader.dyldInCacheMH) else {
            return nil
        }
        return try? MachOFile(
            url: url,
            imagePath: "/usr/lib/dyld",
            headerStartOffsetInCache: numericCast(offset),
            cache: self
        )
    }
}

extension DyldCache {
    public var codeSign: MachOFile.CodeSign? {
        guard let offset = Int(exactly: header.codeSignatureOffset),
              let length = Int(exactly: header.codeSignatureSize),
              let fileSlice = try? fileHandle.fileSlice(
                offset: offset,
                length: length
              ) else {
            return nil
        }
        return .init(fileSlice: fileSlice)
    }
}

extension DyldCache {
    /// Whether `numberOfElements` elements of `elementSize` bytes starting at
    /// `offset` all lie inside the file.
    ///
    /// The values come from the cache header, so they may be out of range for
    /// a truncated or corrupted cache.
    fileprivate func isInFile(
        offset: UInt64,
        numberOfElements: UInt64,
        elementSize: Int
    ) -> Bool {
        let (length, lengthOverflow) = numberOfElements
            .multipliedReportingOverflow(by: UInt64(elementSize))
        let (end, endOverflow) = offset.addingReportingOverflow(length)
        guard !lengthOverflow, !endOverflow else { return false }
        return end <= UInt64(fileHandle.size)
    }
}

extension DyldCache {
    /// Resolves the target of the metadata pointer at the specified file offset.
    /// This is the MachOKit equivalent of dyld's `MetadataVisitor::resolveRebase`.
    /// The top byte may or may not be kept depending on the slide info version:
    /// versions 2 and 3 keep it, while version 5 drops it.
    /// - Parameter offset: file offset of the pointer
    /// - Returns: unslid VM address of the pointer target
    ///
    /// [dyld Implementation](https://github.com/apple-oss-distributions/dyld/blob/66c652a1f1f6b7b5266b8bbfd51cb0965d67cc44/common/MetadataVisitor.cpp#L265)
    public func resolveRebase(at offset: UInt64) -> UInt64? {
        _resolveRebase(at: offset, skipsZeroValue: false)
    }

    /// Resolves the target of the optional metadata pointer at the specified file offset.
    /// This is the MachOKit equivalent of dyld's `MetadataVisitor::resolveOptionalRebase`.
    /// The top byte may or may not be kept depending on the slide info version:
    /// versions 2 and 3 keep it, while version 5 drops it.
    /// - Parameter offset: file offset of the pointer
    /// - Returns: unslid VM address of the pointer target
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/66c652a1f1f6b7b5266b8bbfd51cb0965d67cc44/common/MetadataVisitor.cpp#L435)
    /// `resolveOptionalRebase` differs from `resolveRebase` in that rebasing may or may not actually take place.
    public func resolveOptionalRebase(at offset: UInt64) -> UInt64? {
        _resolveRebase(at: offset, skipsZeroValue: true)
    }
}

extension DyldCache {
    /// Returns a slice starting at an unslid address in this cache hierarchy.
    /// The slice is limited by `maximumLength`, the containing mapping, and the backing file.
    internal func fileSlice(
        atUnslidAddress address: UInt64,
        maximumLength: UInt64
    ) throws -> File.FileSlice? {
        guard let located = try locateValue({ $0.mappingInfo(for: address) }) else {
            return nil
        }
        let mapping = located.value
        let file = located.cache.fileHandle
        let displacement = address - mapping.address
        let (offset, overflow) = mapping.fileOffset.addingReportingOverflow(displacement)
        guard !overflow, let fileOffset = Int(exactly: offset), fileOffset < file.size else {
            return nil
        }
        let length = min(maximumLength, mapping.size - displacement, UInt64(file.size - fileOffset))
        return try file.fileSlice(offset: fileOffset, length: Int(length))
    }
}
