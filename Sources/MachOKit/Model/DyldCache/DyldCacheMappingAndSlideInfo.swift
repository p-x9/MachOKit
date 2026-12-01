//
//  DyldCacheMappingAndSlideInfo.swift
//
//
//  Created by p-x9 on 2024/01/15.
//  
//

import Foundation
#if compiler(>=6.0) || (compiler(>=5.10) && hasFeature(AccessLevelOnImport))
internal import FileIO
#else
@_implementationOnly import FileIO
#endif

public struct DyldCacheMappingAndSlideInfo: LayoutWrapper, Sendable {
    public typealias Layout = dyld_cache_mapping_and_slide_info

    public var layout: Layout

    /// Creates a wrapper for the given C layout.
    public init(layout: Layout) {
        self.layout = layout
    }
}

extension DyldCacheMappingAndSlideInfo {
    /// Flags of mapping
    public var flags: DyldCacheMappingFlags {
        .init(rawValue: layout.flags)
    }

    /// Max vm protection of this mapping
    public var maxProtection: VMProtection {
        .init(rawValue: VMProtection.RawValue(bitPattern: layout.maxProt))
    }

    /// Initial vm protection of this mapping
    public var initialProtection: VMProtection {
        .init(rawValue: VMProtection.RawValue(bitPattern: layout.initProt))
    }
}

extension DyldCacheMappingAndSlideInfo {
    public func slideInfoVersion(
        in cache: DyldCache
    ) -> DyldCacheSlideInfo.Version? {
        _slideInfoVersion(in: cache)
    }

    public func slideInfo(
        in cache: DyldCache
    ) -> DyldCacheSlideInfo? {
        _slideInfo(in: cache)
    }

    public func slideInfoVersion(
        in cache: FullDyldCache
    ) -> DyldCacheSlideInfo.Version? {
        _slideInfoVersion(in: cache)
    }

    public func slideInfo(
        in cache: FullDyldCache
    ) -> DyldCacheSlideInfo? {
        _slideInfo(in: cache)
    }

    func slideInfoVersion<Cache: _DyldCacheFileRepresentable>(
        in cache: Cache
    ) -> DyldCacheSlideInfo.Version? {
        _slideInfoVersion(in: cache)
    }

    func slideInfo<Cache: _DyldCacheFileRepresentable>(
        in cache: Cache
    ) -> DyldCacheSlideInfo? {
        _slideInfo(in: cache)
    }

    internal func _slideInfoVersion<Cache: _DyldCacheFileRepresentable>(
        in cache: Cache
    ) -> DyldCacheSlideInfo.Version? {
        DyldCacheSlideInfo.readVersion(fileOffset: layout.slideInfoFileOffset, in: cache.fileHandle)
    }

    private func _slideInfo<Cache: _DyldCacheFileRepresentable>(
        in cache: Cache
    ) -> DyldCacheSlideInfo? {
        guard let version = _slideInfoVersion(in: cache) else { return nil }
        return _slideInfo(version: version, in: cache)
    }

    internal func _slideInfo<Cache: _DyldCacheFileRepresentable>(
        version: DyldCacheSlideInfo.Version,
        in cache: Cache
    ) -> DyldCacheSlideInfo? {
        DyldCacheSlideInfo.read(
            version: version,
            fileOffset: layout.slideInfoFileOffset,
            size: layout.slideInfoFileSize,
            in: cache.fileHandle
        )
    }
}

extension DyldCacheMappingAndSlideInfo {
    // [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/66c652a1f1f6b7b5266b8bbfd51cb0965d67cc44/common/DyldSharedCache.cpp#L305)
    public var mappingName: String? {
        switch maxProtection {
        case _ where maxProtection.contains(.execute):
            if flags.contains(.textStubs) {
                return  "__TEXT_STUBS"
            } else {
                return "__TEXT"
            }
        case _ where maxProtection.contains(.write):
            if flags.contains(.authData) {
                if flags.contains(.dirtyData) {
                    return "__AUTH_DIRTY"
                } else if flags.contains(.constTproData) {
                    return "__AUTH_TPRO_CONST"
                } else if flags.contains(.constData) {
                    return "__AUTH_CONST"
                } else {
                    return "__AUTH"
                }
            } else {
                if flags.contains(.dirtyData) {
                    return "__DATA_DIRTY"
                } else if flags.contains(.constTproData) {
                    return "__TPRO_CONST"
                } else if flags.contains(.constData) {
                    return "__DATA_CONST"
                } else {
                    return "__DATA"
                }
            }
        case _ where maxProtection.contains(.read):
            if flags.contains(.readOnlyData) {
                return "__READ_ONLY"
            } else {
                return "__LINKEDIT"
            }
        default: return nil
        }
    }
}

extension DyldCacheMappingAndSlideInfo {
    internal func withFileOffset(_ value: UInt64) -> Self {
        var layout = layout
        layout.fileOffset = value
        return .init(layout: layout)
    }

    internal func withSlideInfoFileOffset(_ value: UInt64) -> Self {
        var layout = layout
        layout.slideInfoFileOffset = value
        return .init(layout: layout)
    }
}
