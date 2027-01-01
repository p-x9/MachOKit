//
//  DyldCachePrewarming.swift
//  MachOKit
//
//  Created by p-x9 on 2025/05/13
//  
//

import Foundation
import MachOKitC

public struct DyldCachePrewarming: LayoutWrapper, Sendable {
    public typealias Layout = dyld_prewarming_header

    public var layout: Layout
    /// offset from start address of main cache
    public let offset: UInt64
}

extension DyldCachePrewarming {
    public func entries(in cache: DyldCacheLoaded) -> MemorySequence<DyldCachePrewarmingEntry>? {
        .init(
            basePointer: cache.ptr
                .advanced(by: numericCast(offset))
                .advanced(by: layoutOffset(of: \.entries))
                .assumingMemoryBound(to: DyldCachePrewarmingEntry.self),
            numberOfElements: numericCast(layout.count)
        )
    }

    public func entries(in cache: DyldCache) -> DataSequence<DyldCachePrewarmingEntry>? {
        _entries(in: cache)
    }

    public func entries(in cache: FullDyldCache) -> DataSequence<DyldCachePrewarmingEntry>? {
        _entries(in: cache)
    }
}

extension DyldCachePrewarming {
    internal func _entries<Cache: _DyldCacheFileRepresentable>(
        in cache: Cache
    ) -> DataSequence<DyldCachePrewarmingEntry>? {
        let offset = offset + numericCast(layoutOffset(of: \.entries))
        guard let baseAddress = cache.mainCacheUnslidLoadAddress else { return nil }
        guard let resolvedOffset = cache.fileOffset(
            of: baseAddress + offset
        ) else {
            return nil
        }
        return cache.fileHandle.readDataSequence(
            offset: resolvedOffset,
            numberOfElements: numericCast(layout.count)
        )
    }
}

extension DyldCachePrewarming {
    public var size: Int {
        layoutSize + DyldCachePrewarmingEntry.layoutSize * numericCast(layout.count)
    }
}
