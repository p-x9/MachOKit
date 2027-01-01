//
//  FullDyldCache.swift
//  MachOKit
//
//  Created by p-x9 on 2025/07/13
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

/// `FullDyldCache` is a high-level abstraction that represents a complete dyld shared cache
/// composed of a main cache file and all its associated subcaches.
///
/// It allows unified access to Mach-O files and metadata across all cache segments,
/// combining them into a single virtual view. This class is useful for analyzing
/// or extracting information from the entire dyld shared cache as if it were a single file.
///
/// - Important: The ``FullDyldCache`` requires the path to the main cache file.
///   It automatically detects and opens all related subcache files.
///
/// - SeeAlso: ``DyldCache``, ``DyldCacheRepresentable``
public class FullDyldCache: DyldCacheRepresentable, _DyldCacheFileRepresentable {
    typealias File = ConcatenatedMemoryMappedFile

    /// URL of loaded dyld cache file
    public let url: URL
    let fileHandle: File
    let _fileHandleIdentity: FileHandleIdentityBox

    // Retain the symbol cache
    private var _symbolCache: DyldCache?
    private var _mappingInfos: [DyldCacheMappingInfo]?
    private var _mappingAndSlideInfos: [DyldCacheMappingAndSlideInfo]?

    public var headerSize: Int {
        header.actualSize
    }

    /// Header for dyld cache
    public let header: DyldCacheHeader

    /// Target CPU info.
    ///
    /// It is obtained based on magic.
    public let cpu: CPU

    public let subCacheSuffixes: [String]

    /// URLs of the main cache file and all its subcache files
    public let urls: [URL]

    // Headers of sub caches, preloaded to avoid re-reading them
    // every time a `DyldCache` is assembled
    internal let subCacheHeaders: [DyldCacheHeader]

    public init(url: URL) throws {
        self.url = url

        let mainCache = try DyldCache(url: url)

        let subCacheSuffixes = mainCache.subCaches?.map {
            $0.fileSuffix
        } ?? []
        var urls = [url]
        urls += subCacheSuffixes.map {
            URL(fileURLWithPath: url.path + $0, isDirectory: false)
        }

        let fileHandle: File = try .open(
            urls: urls,
            isWritable: false
        )
        self.fileHandle = fileHandle
        self._fileHandleIdentity = FileHandleIdentityStore.identity(
            for: fileHandle
        )
        self.header = mainCache.header
        self.cpu = mainCache.cpu
        self.subCacheSuffixes = subCacheSuffixes
        self.subCacheHeaders = try fileHandle._files[1...].map {
            try $0._file.read(offset: 0)
        }
        self.urls = urls
    }
}

extension FullDyldCache {
    /// Header for main dyld cache
    /// When this dyld cache is a subcache, represent the header of the main cache
    public var mainCacheHeader: DyldCacheHeader { header }
}

extension FullDyldCache {
    public var mainCache: DyldCache {
        let cache: DyldCache = .init(
            unsafeFileHandle: fileHandle._files[0]._file,
            url: url,
            cpu: cpu,
            header: header,
            mainCache: nil
        )
        cache._fullCache = self
        cache._symbolCache = _symbolCache
        return cache
    }

    public var subCaches: [DyldCache] {
        return (1..<fileHandle._files.count).map {
            cache(atIndex: $0)
        }
    }

    public var allCaches: [DyldCache] {
        [mainCache] + subCaches
    }
}

extension FullDyldCache {
    /// Sequence of mapping infos
    public var mappingInfos: [DyldCacheMappingInfo]? {
        if let _mappingInfos { return _mappingInfos }
        let mappingInfos = zip(fileHandle._files, allCaches).compactMap { file, cache in
            cache.mappingInfos?
                .map {
                    $0.withFileOffset(
                        $0.fileOffset + numericCast(file.offset)
                    )
                }
        }.flatMap { $0 }
        _mappingInfos = mappingInfos
        return mappingInfos
    }

    /// Sequence of mapping and slide infos, including records derived from legacy headers.
    public var mappingAndSlideInfos: [DyldCacheMappingAndSlideInfo]? {
        if let _mappingAndSlideInfos { return _mappingAndSlideInfos }
        let mappingAndSlideInfos = zip(fileHandle._files, allCaches).compactMap { file, cache in
            cache.mappingAndSlideInfos?
                .map {
                    $0.withFileOffset(
                        $0.fileOffset + numericCast(file.offset)
                    )
                    .withSlideInfoFileOffset(
                        $0.slideInfoFileOffset == 0
                            ? 0
                            : $0.slideInfoFileOffset + numericCast(file.offset)
                    )
                }
        }.flatMap { $0 }
        _mappingAndSlideInfos = mappingAndSlideInfos
        return mappingAndSlideInfos
    }

    /// Sequence of image infos.
    public var imageInfos: DataSequence<DyldCacheImageInfo>? {
        mainCache.imageInfos
    }

    /// Sequence of image text infos.
    public var imageTextInfos: DataSequence<DyldCacheImageTextInfo>? {
        mainCache.imageTextInfos
    }

    /// Sub cache type
    ///
    /// Check if entry type is `dyld_subcache_entry_v1` or `dyld_subcache_entry`
    public var subCacheEntryType: DyldSubCacheEntryType? {
        mainCache.subCacheEntryType
    }

    // Sequence of sub caches
    public typealias SubCaches = DyldCache.SubCaches
    @_implements(DyldCacheRepresentable, subCaches)
    public var _subCaches: SubCaches? {
        mainCache.subCaches
    }

    /// DyldCache containing unmapped local symbols
    public var symbolCache: DyldCache? {
        get throws {
            if let _symbolCache = _symbolCache { return _symbolCache }
            let symbolCache = try mainCache.symbolCache
            _symbolCache = symbolCache
            return symbolCache
        }
    }

    /// Local symbol info
    public var localSymbolsInfo: DyldCacheLocalSymbolsInfo? {
        zip(allCaches, fileHandle._files)
            .lazy
            .compactMap { cache, file in
                var info = cache.localSymbolsInfo
                info?.offset += file.offset
                return info
            }
            .first
    }
}

extension FullDyldCache {
    /// Sequence of MachO information contained in this cache
    public func machOFiles() -> AnySequence<MachOFile> {
        guard let imageInfos else { return AnySequence([]) }
        let mainCache = self.mainCache
        let machOFiles = imageInfos
            .lazy
            .compactMap { info in
                guard let fileOffset = self.fileOffset(of: info.address),
                      let imagePath = info.path(in: self) else {
                    return nil
                }
                return (imagePath, fileOffset)
            }
            .compactMap { (imagePath: String, fileOffset: UInt64) ->
                MachOFile? in
                guard let index = self.fileIndex(forFileOffset: fileOffset) else {
                    return nil
                }
                let cache = self.cache(atIndex: index, mainCache: mainCache)
                let segment = self.fileHandle._files[index]
                return try? .init(
                    url: cache.url,
                    imagePath: imagePath,
                    headerStartOffsetInCache: numericCast(fileOffset) - segment.offset,
                    cache: cache
                )
            }

        return AnySequence(machOFiles)
    }

    public var dyld: MachOFile? {
        guard let fileOffset = fileOffset(of: header.dyldInCacheMH) else {
            return nil
        }
        guard let (cache, segment) = cacheAndFileSegment(forFileOffset: fileOffset) else {
            return nil
        }
        return try? MachOFile(
            url: cache.url,
            imagePath: "/usr/lib/dyld",
            headerStartOffsetInCache: numericCast(fileOffset) - segment.offset,
            cache: cache
        )
    }
}

extension FullDyldCache {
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

extension FullDyldCache {
    /// Returns the cache file URL that contains the specified file offset in the full cache.
    /// - Parameter fileOffset: A file offset from the start of the full cache's concatenated file view.
    /// - Returns: The cache file URL that contains `fileOffset`, or `nil` if the offset is outside the full cache.
    public func url(forFileOffset fileOffset: UInt64) -> URL? {
        guard let index = fileIndex(forFileOffset: fileOffset) else { return nil }
        return urls[index]
    }

    /// Returns the file segment that contains the specified file offset in the full cache.
    /// - Parameter fileOffset: A file offset from the start of the full cache's concatenated file view.
    /// - Returns: The file segment that contains `fileOffset`, or `nil` if the offset is outside the full cache.
    internal func fileSegment(forFileOffset fileOffset: UInt64) -> File.FileSegment? {
        try? fileHandle._file(for: numericCast(fileOffset))
    }

    /// Returns the cache file URL and file segment that contain the specified file offset in the full cache.
    /// - Parameter fileOffset: A file offset from the start of the full cache's concatenated file view.
    /// - Returns: The cache file URL and file segment that contain `fileOffset`, or `nil` if the offset is outside the full cache.
    internal func urlAndFileSegment(forFileOffset fileOffset: UInt64) -> (URL, File.FileSegment)? {
        guard let index = fileIndex(forFileOffset: fileOffset) else { return nil }
        return (urls[index], fileHandle._files[index])
    }

    /// Returns the cache and file segment that contain the specified file offset in the full cache.
    /// - Parameter fileOffset: A file offset from the start of the full cache's concatenated file view.
    /// - Returns: The cache and file segment that contain `fileOffset`, or `nil` if the offset is outside the full cache.
    internal func cacheAndFileSegment(forFileOffset fileOffset: UInt64) -> (DyldCache, File.FileSegment)? {
        guard let index = fileIndex(forFileOffset: fileOffset) else { return nil }
        return (cache(atIndex: index), fileHandle._files[index])
    }

    private func fileIndex(forFileOffset fileOffset: UInt64) -> Int? {
        fileHandle._files.firstIndex(
            where: {
                $0.offset <= fileOffset && fileOffset < $0.offset + $0.size
            }
        )
    }

    /// Returns the cache file that contains the specified file offset in the full cache.
    /// - Parameter fileOffset: A file offset from the start of the full cache's concatenated file view.
    /// - Returns: The `DyldCache` that contains `fileOffset`, or `nil` if the offset is outside the full cache.
    public func cache(forFileOffset fileOffset: UInt64) -> DyldCache? {
        guard let index = fileIndex(forFileOffset: fileOffset) else { return nil }
        return cache(atIndex: index)
    }

    /// Returns the cache file that contains the specified unslid address.
    /// - Parameter address: The unslid virtual memory address.
    /// - Returns: The `DyldCache` that contains `address`, or `nil` if the address is not mapped.
    public func cache(for address: UInt64) -> DyldCache? {
        cacheAndFileOffset(for: address)?.cache
    }

    /// Converts an unslid address into the cache that contains it and the file offset within that cache.
    /// - Parameter address: The unslid virtual memory address.
    /// - Returns: The cache that contains `address` and the file offset relative to the start of that cache file.
    public func cacheAndFileOffset(
        for address: UInt64
    ) -> (cache: DyldCache, fileOffset: UInt64)? {
        guard let offset = fileOffset(of: address),
              let (cache, segment) = cacheAndFileSegment(forFileOffset: offset) else {
            return nil
        }
        return (cache, offset - numericCast(segment.offset))
    }

    public func cache(for url: URL) -> DyldCache? {
        guard let index = urls.firstIndex(of: url) else { return nil }
        return cache(atIndex: index)
    }
}

extension FullDyldCache {
    @available(*, deprecated, renamed: "url(forFileOffset:)")
    public func url(forOffset offset: UInt64) -> URL? {
        url(forFileOffset: offset)
    }

    @available(*, deprecated, renamed: "fileSegment(forFileOffset:)")
    internal func fileSegment(forOffset offset: UInt64) -> File.FileSegment? {
        fileSegment(forFileOffset: offset)
    }

    @available(*, deprecated, renamed: "urlAndFileSegment(forFileOffset:)")
    internal func urlAndFileSegment(forOffset offset: UInt64) -> (URL, File.FileSegment)? {
        urlAndFileSegment(forFileOffset: offset)
    }

    @available(*, deprecated, renamed: "cacheAndFileSegment(forFileOffset:)")
    internal func cacheAndFileSegment(forOffset offset: UInt64) -> (DyldCache, File.FileSegment)? {
        cacheAndFileSegment(forFileOffset: offset)
    }

    @available(*, deprecated, renamed: "cache(forFileOffset:)")
    public func cache(forOffset offset: UInt64) -> DyldCache? {
        cache(forFileOffset: offset)
    }
}

extension FullDyldCache {
    /// Assemble the `DyldCache` for the file at `index` from the
    /// preloaded header, without re-reading it from the file
    internal func cache(
        atIndex index: Int,
        mainCache: DyldCache? = nil
    ) -> DyldCache {
        if index == 0 { return mainCache ?? self.mainCache }
        let cache: DyldCache = .init(
            unsafeFileHandle: fileHandle._files[index]._file,
            url: urls[index],
            cpu: cpu,
            header: subCacheHeaders[index - 1],
            mainCache: mainCache,
            mainCacheHeader: header
        )
        cache._fullCache = self
        return cache
    }
}

extension FullDyldCache {
    public func mappingInfo(for address: UInt64) -> DyldCacheMappingInfo? {
        guard let mappings = self.mappingInfos else { return nil }
        return findMappingInfo(in: mappings, containingAddress: address)
    }

    public func mappingInfo(
        forFileOffset offset: UInt64
    ) -> DyldCacheMappingInfo? {
        guard let mappings = self.mappingInfos else { return nil }
        return findMappingInfo(in: mappings, containingFileOffset: offset)
    }

    public func mappingAndSlideInfo(
        for address: UInt64
    ) -> DyldCacheMappingAndSlideInfo? {
        guard let mappings = self.mappingAndSlideInfos else { return nil }
        return findMappingAndSlideInfo(in: mappings, containingAddress: address)
    }

    @inline(__always)
    public func mappingAndSlideInfo(
        forFileOffset offset: UInt64
    ) -> DyldCacheMappingAndSlideInfo? {
        guard let mappings = self.mappingAndSlideInfos else { return nil }
        return findMappingAndSlideInfo(
            in: mappings,
            containingFileOffset: offset
        )
    }
}

extension FullDyldCache {
    private static let mappingBinarySearchThreshold = 64

    @inline(__always)
    private func findMappingInfo(
        in mappings: [DyldCacheMappingInfo],
        containingAddress address: UInt64
    ) -> DyldCacheMappingInfo? {
        if mappings.count < Self.mappingBinarySearchThreshold {
            for mapping in mappings {
                let start = mapping.address
                if address >= start && address - start < mapping.size {
                    return mapping
                }
            }
            return nil
        }

        var lower = mappings.startIndex
        var upper = mappings.endIndex
        while lower != upper {
            let middle = lower + (upper - lower) / 2
            if mappings[middle].address <= address {
                lower = middle + 1
            } else {
                upper = middle
            }
        }

        guard lower != mappings.startIndex else { return nil }
        let candidate = mappings[lower - 1]
        let start = candidate.address
        return address >= start && address - start < candidate.size
            ? candidate
            : nil
    }

    @inline(__always)
    private func findMappingInfo(
        in mappings: [DyldCacheMappingInfo],
        containingFileOffset offset: UInt64
    ) -> DyldCacheMappingInfo? {
        if mappings.count < Self.mappingBinarySearchThreshold {
            for mapping in mappings {
                let start = mapping.fileOffset
                if offset >= start && offset - start < mapping.size {
                    return mapping
                }
            }
            return nil
        }

        var lower = mappings.startIndex
        var upper = mappings.endIndex
        while lower != upper {
            let middle = lower + (upper - lower) / 2
            if mappings[middle].fileOffset <= offset {
                lower = middle + 1
            } else {
                upper = middle
            }
        }

        guard lower != mappings.startIndex else { return nil }
        let candidate = mappings[lower - 1]
        let start = candidate.fileOffset
        return offset >= start && offset - start < candidate.size
            ? candidate
            : nil
    }

    @inline(__always)
    private func findMappingAndSlideInfo(
        in mappings: [DyldCacheMappingAndSlideInfo],
        containingAddress address: UInt64
    ) -> DyldCacheMappingAndSlideInfo? {
        if mappings.count < Self.mappingBinarySearchThreshold {
            for mapping in mappings {
                let start = mapping.address
                if address >= start && address - start < mapping.size {
                    return mapping
                }
            }
            return nil
        }

        var lower = mappings.startIndex
        var upper = mappings.endIndex
        while lower != upper {
            let middle = lower + (upper - lower) / 2
            if mappings[middle].address <= address {
                lower = middle + 1
            } else {
                upper = middle
            }
        }

        guard lower != mappings.startIndex else { return nil }
        let candidate = mappings[lower - 1]
        let start = candidate.address
        return address >= start && address - start < candidate.size
            ? candidate
            : nil
    }

    @inline(__always)
    private func findMappingAndSlideInfo(
        in mappings: [DyldCacheMappingAndSlideInfo],
        containingFileOffset offset: UInt64
    ) -> DyldCacheMappingAndSlideInfo? {
        if mappings.count < Self.mappingBinarySearchThreshold {
            for mapping in mappings {
                let start = mapping.fileOffset
                if offset >= start && offset - start < mapping.size {
                    return mapping
                }
            }
            return nil
        }

        var lower = mappings.startIndex
        var upper = mappings.endIndex
        while lower != upper {
            let middle = lower + (upper - lower) / 2
            if mappings[middle].fileOffset <= offset {
                lower = middle + 1
            } else {
                upper = middle
            }
        }

        guard lower != mappings.startIndex else { return nil }
        let candidate = mappings[lower - 1]
        let start = candidate.fileOffset
        return offset >= start && offset - start < candidate.size
            ? candidate
            : nil
    }
}
