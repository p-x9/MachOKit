//
//  DyldCacheSlideInfo.swift
//
//
//  Created by p-x9 on 2024/07/23
//  
//

import Foundation
import MachOKitC
#if compiler(>=6.0) || (compiler(>=5.10) && hasFeature(AccessLevelOnImport))
internal import FileIO
#else
@_implementationOnly import FileIO
#endif

public enum DyldCacheSlideInfo: Sendable {
    case v1(DyldCacheSlideInfo1)
    case v2(DyldCacheSlideInfo2)
    case v3(DyldCacheSlideInfo3)
    case v4(DyldCacheSlideInfo4)
    case v5(DyldCacheSlideInfo5)
}

extension DyldCacheSlideInfo {
    public enum Version: Int, Sendable {
        case none
        case v1 = 1, v2, v3, v4, v5
    }
}

extension DyldCacheSlideInfo.Version: Comparable {
    public static func < (lhs: DyldCacheSlideInfo.Version, rhs: DyldCacheSlideInfo.Version) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension DyldCacheSlideInfo {
    public var version: Version {
        switch self {
        case .v1: .v1
        case .v2: .v2
        case .v3: .v3
        case .v4: .v4
        case .v5: .v5
        }
    }
}

extension DyldCacheSlideInfo {
    static func readVersion(
        fileOffset: UInt64,
        in file: some MemoryMappedFileIOProtocol
    ) -> Version? {
        guard let offset = Int(exactly: fileOffset),
              offset > 0,
              let region = try? file.unsafeRegion(at: offset),
              region.count >= MemoryLayout<UInt32>.size,
              let version = Int(exactly: region.pointer.loadUnaligned(as: UInt32.self)) else {
            return nil
        }
        return Version(rawValue: version)
    }

    static func read(
        version: Version,
        fileOffset: UInt64,
        size: UInt64,
        in file: some MemoryMappedFileIOProtocol
    ) -> Self? {
        guard let offset = Int(exactly: fileOffset),
              offset > 0,
              let length = Int(exactly: size),
              length >= MemoryLayout<UInt32>.size,
              let region = try? file.unsafeRegion(at: offset),
              length <= region.count else {
            return nil
        }

        func readLayout<T>(_ type: T.Type) -> T? {
            guard MemoryLayout<T>.size <= length else { return nil }
            return region.pointer.loadUnaligned(as: type)
        }

        switch version {
        case .none:
            return nil
        case .v1:
            return readLayout(DyldCacheSlideInfo1.Layout.self).map {
                .v1(.init(layout: $0, offset: offset))
            }
        case .v2:
            return readLayout(DyldCacheSlideInfo2.Layout.self).map {
                .v2(.init(layout: $0, offset: offset))
            }
        case .v3:
            return readLayout(DyldCacheSlideInfo3.Layout.self).map {
                .v3(.init(layout: $0, offset: offset))
            }
        case .v4:
            return readLayout(DyldCacheSlideInfo4.Layout.self).map {
                .v4(.init(layout: $0, offset: offset))
            }
        case .v5:
            return readLayout(DyldCacheSlideInfo5.Layout.self).map {
                .v5(.init(layout: $0, offset: offset))
            }
        }
    }
}
