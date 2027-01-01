//
//  DyldChainedFixupPointerInfo.swift
//
//
//  Created by p-x9 on 2024/02/17.
//  
//

import Foundation

// https://github.com/apple-oss-distributions/dyld/blob/d1a0f6869ece370913a3f749617e457f3b4cd7c4/common/MachOLayout.cpp#L2094

public enum DyldChainedFixupPointerInfo: Sendable {
    /// DYLD_CHAINED_PTR_ARM64E
    case arm64e(ARM64E)
    /// DYLD_CHAINED_PTR_64
    case _64(General64)
    /// DYLD_CHAINED_PTR_32
    case _32(General32)
    /// DYLD_CHAINED_PTR_32_CACHE
    case _32_cache(General32Cache)
    /// DYLD_CHAINED_PTR_32_FIRMWARE
    case _32_firmware(General32Firmware)
    /// DYLD_CHAINED_PTR_64_OFFSET
    case _64_offset(General64)
    /// DYLD_CHAINED_PTR_ARM64E_KERNEL
    case arm64e_kernel(ARM64E)
    /// DYLD_CHAINED_PTR_64_KERNEL_CACHE
    case _64_kernel_cache(General64Cache)
    /// DYLD_CHAINED_PTR_ARM64E_USERLAND
    case arm64e_userland(ARM64E)
    /// DYLD_CHAINED_PTR_ARM64E_FIRMWARE
    case arm64e_firmware(ARM64E)
    /// DYLD_CHAINED_PTR_X86_64_KERNEL_CACHE
    case x86_64_kernel_cache(General64Cache)
    /// DYLD_CHAINED_PTR_ARM64E_USERLAND24
    case arm64e_userland24(ARM64EUserland24)
    /// DYLD_CHAINED_PTR_ARM64E_SHARED_CACHE
    case arm64e_shared_cache(ARM64ESharedCache)
    /// DYLD_CHAINED_PTR_ARM64E_SEGMENTED
    case arm64e_segmented(ARM64ESegmented)
}

extension DyldChainedFixupPointerInfo {
    /// Decodes a pointer using a format of the matching bit width.
    /// Returns `nil` when the format does not match the raw value width.
    @inline(__always)
    public init?(
        rawValue: UInt64,
        pointerFormat: DyldChainedFixupPointerFormat
    ) {
        switch pointerFormat {
        case .arm64e:
            self = .arm64e(.init(rawValue: rawValue))
        case .arm64e_kernel:
            self = .arm64e_kernel(.init(rawValue: rawValue))
        case .arm64e_userland:
            self = .arm64e_userland(.init(rawValue: rawValue))
        case .arm64e_firmware:
            self = .arm64e_firmware(.init(rawValue: rawValue))
        case .arm64e_userland24:
            self = .arm64e_userland24(.init(rawValue: rawValue))
        case .arm64e_shared_cache:
            self = .arm64e_shared_cache(.init(rawValue: rawValue))
        case .arm64e_segmented:
            self = .arm64e_segmented(.init(rawValue: rawValue))
        case ._64:
            self = ._64(.init(rawValue: rawValue))
        case ._64_offset:
            self = ._64_offset(.init(rawValue: rawValue))
        case ._64_kernel_cache:
            self = ._64_kernel_cache(.init(rawValue: rawValue))
        case .x86_64_kernel_cache:
            self = .x86_64_kernel_cache(.init(rawValue: rawValue))
        case ._32, ._32_cache, ._32_firmware:
            return nil
        }
    }

    /// Decodes a pointer using a format of the matching bit width.
    /// Returns `nil` when the format does not match the raw value width.
    @inline(__always)
    public init?(
        rawValue: UInt32,
        pointerFormat: DyldChainedFixupPointerFormat
    ) {
        switch pointerFormat {
        case ._32:
            self = ._32(.init(rawValue: rawValue))
        case ._32_cache:
            self = ._32_cache(.init(rawValue: rawValue))
        case ._32_firmware:
            self = ._32_firmware(.init(rawValue: rawValue))
        default:
            return nil
        }
    }
}

extension DyldChainedFixupPointerInfo {
    public var pointerFormat: DyldChainedFixupPointerFormat {
        switch self {
        case .arm64e: .arm64e
        case ._64: ._64
        case ._32: ._32
        case ._32_cache: ._32_cache
        case ._32_firmware: ._32_firmware
        case ._64_offset: ._64_offset
        case .arm64e_kernel: .arm64e_kernel
        case ._64_kernel_cache: ._64_kernel_cache
        case .arm64e_userland: .arm64e_userland
        case .arm64e_firmware: .arm64e_firmware
        case .x86_64_kernel_cache: .x86_64_kernel_cache
        case .arm64e_userland24: .arm64e_userland24
        case .arm64e_shared_cache: .arm64e_shared_cache
        case .arm64e_segmented: .arm64e_segmented
        }
    }
}

extension DyldChainedFixupPointerInfo {
    public var next: Int {
        switch self {
        case let .arm64e(info): info.next
        case let ._64(info): info.next
        case let ._32(info): info.next
        case let ._32_cache(info): info.next
        case let ._32_firmware(info): info.next
        case let ._64_offset(info): info.next
        case let .arm64e_kernel(info): info.next
        case let ._64_kernel_cache(info): info.next
        case let .arm64e_userland(info): info.next
        case let .arm64e_firmware(info): info.next
        case let .x86_64_kernel_cache(info): info.next
        case let .arm64e_userland24(info): info.next
        case let .arm64e_shared_cache(info): info.next
        case let .arm64e_segmented(info): info.next
        }
    }

    /// Distance in bytes from this pointer to the next one in the chain.
    ///
    /// This is `next` scaled by the ``DyldChainedFixupPointerFormat/stride``
    /// of the pointer format. `0` means this is the last pointer in the chain.
    public var nextOffset: Int {
        next * pointerFormat.stride
    }

    public var type: ContentType {
        switch self {
        case let .arm64e(info): info.type
        case let ._64(info): info.type
        case let ._32(info): info.type
        case let ._32_cache(info): info.type
        case let ._32_firmware(info): info.type
        case let ._64_offset(info): info.type
        case let .arm64e_kernel(info): info.type
        case let ._64_kernel_cache(info): info.type
        case let .arm64e_userland(info): info.type
        case let .arm64e_firmware(info): info.type
        case let .x86_64_kernel_cache(info): info.type
        case let .arm64e_userland24(info): info.type
        case let .arm64e_shared_cache(info): info.type
        case let .arm64e_segmented(info): info.type
        }
    }

    public var rebase: (any DyldChainedPointerContentRebase)? {
        switch self {
        case let .arm64e(info): info.rebase
        case let ._64(info): info.rebase
        case let ._32(info): info.rebase
        case let ._32_cache(info): info.rebase
        case let ._32_firmware(info): info.rebase
        case let ._64_offset(info): info.rebase
        case let .arm64e_kernel(info): info.rebase
        case let ._64_kernel_cache(info): info.rebase
        case let .arm64e_userland(info): info.rebase
        case let .arm64e_firmware(info): info.rebase
        case let .x86_64_kernel_cache(info): info.rebase
        case let .arm64e_userland24(info): info.rebase
        case let .arm64e_shared_cache(info): info.rebase
        case let .arm64e_segmented(info): info.rebase
        }
    }

    public var bind: (any DyldChainedPointerContentBind)? {
        switch self {
        case let .arm64e(info): info.bind
        case let ._64(info): info.bind
        case let ._32(info): info.bind
        case let ._32_cache(info): info.bind
        case let ._32_firmware(info): info.bind
        case let ._64_offset(info): info.bind
        case let .arm64e_kernel(info): info.bind
        case let ._64_kernel_cache(info): info.bind
        case let .arm64e_userland(info): info.bind
        case let .arm64e_firmware(info): info.bind
        case let .x86_64_kernel_cache(info): info.bind
        case let .arm64e_userland24(info): info.bind
        case let .arm64e_shared_cache(info): info.bind
        case let .arm64e_segmented(info): info.bind
        }
    }
}

extension DyldChainedFixupPointerInfo {
    public enum ContentType: Sendable {
        case bind
        case rebase
    }
}

extension DyldChainedFixupPointerInfo {
    /// Reads only the `next` field of a raw pointer, without decoding the rest.
    ///
    /// Every kind of pointer in a format (rebase, bind, auth) keeps `next`
    /// at the same bits, so it is read through the format's rebase layout.
    /// For 32-bit formats, only the low 32 bits of `rawValue` are used.
    @inline(__always)
    static func next(
        ofRawValue rawValue: UInt64,
        pointerFormat: DyldChainedFixupPointerFormat
    ) -> Int {
        switch pointerFormat {
        case .arm64e, .arm64e_kernel, .arm64e_userland, .arm64e_firmware, .arm64e_userland24:
            DyldChainedPtrArm64eRebase(layout: autoBitCast(rawValue)).next
        case .arm64e_shared_cache:
            DyldChainedPtrArm64eSharedCacheRebase(layout: autoBitCast(rawValue)).next
        case .arm64e_segmented:
            DyldChainedPtrArm64eSegmentedRebase(layout: autoBitCast(rawValue)).next
        case ._64, ._64_offset:
            DyldChainedPtr64Rebase(layout: autoBitCast(rawValue)).next
        case ._64_kernel_cache, .x86_64_kernel_cache:
            DyldChainedPtr64KernelCacheRebase(layout: autoBitCast(rawValue)).next
        case ._32:
            DyldChainedPtr32Rebase(layout: autoBitCast(UInt32(truncatingIfNeeded: rawValue))).next
        case ._32_cache:
            DyldChainedPtr32CacheRebase(layout: autoBitCast(UInt32(truncatingIfNeeded: rawValue))).next
        case ._32_firmware:
            DyldChainedPtr32FirmwareRebase(layout: autoBitCast(UInt32(truncatingIfNeeded: rawValue))).next
        }
    }
}
