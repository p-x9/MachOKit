//
//  DyldChainedFixupPointer.swift
//
//
//  Created by p-x9 on 2024/02/19.
//  
//

import Foundation

public struct DyldChainedFixupPointer: Sendable {
    /// The fixup's location. For Mach-O chained fixups, this is a VM offset
    /// relative to the image's preferred load address.
    public let offset: Int
    public let fixupInfo: DyldChainedFixupPointerInfo

    /// Creates a fixup with its offset and decoded pointer information.
    public init(offset: Int, fixupInfo: DyldChainedFixupPointerInfo) {
        self.offset = offset
        self.fixupInfo = fixupInfo
    }
}

extension DyldChainedFixupPointer {
    @inline(__always)
    static func walkChain(
        startOffset: Int,
        pointerOffsetBias: Int,
        pointerFormat: DyldChainedFixupPointerFormat,
        pointers: inout [Self],
        fixupInfoAtOffset: (Int) -> DyldChainedFixupPointerInfo?
    ) -> Bool {
        var offset = startOffset

        while true {
            guard let fixupInfo = fixupInfoAtOffset(offset) else {
                return false
            }

            let (pointerOffset, pointerOffsetOverflow) = pointerOffsetBias
                .addingReportingOverflow(offset)
            guard !pointerOffsetOverflow else {
                return false
            }
            pointers.append(
                .init(offset: pointerOffset, fixupInfo: fixupInfo)
            )

            guard fixupInfo.next != 0 else {
                return true
            }
            let (distance, distanceOverflow) = pointerFormat.stride
                .multipliedReportingOverflow(by: fixupInfo.next)
            let (nextOffset, nextOffsetOverflow) = offset
                .addingReportingOverflow(distance)
            guard !distanceOverflow,
                  !nextOffsetOverflow,
                  nextOffset > offset else {
                return false
            }
            offset = nextOffset
        }
    }
}

extension DyldChainedFixupPointer {
    public func rebaseTargetRuntimeOffset(
        for cache: DyldCache, // dummy
        preferedLoadAddress: UInt64
    ) -> UInt64? {
        _rebaseTargetRuntimeOffset(
            cache: cache,
            machO: nil,
            preferedLoadAddress: preferedLoadAddress
        )
    }

    public func rebaseTargetRuntimeOffset(
        for cache: FullDyldCache, // dummy
        preferedLoadAddress: UInt64
    ) -> UInt64? {
        _rebaseTargetRuntimeOffset(
            cache: nil,
            machO: nil,
            preferedLoadAddress: preferedLoadAddress
        )
    }

    func rebaseTargetRuntimeOffset<Cache: _DyldCacheFileRepresentable>(
        for cache: Cache, // dummy
        preferedLoadAddress: UInt64
    ) -> UInt64? {
        _rebaseTargetRuntimeOffset(
            cache: nil,
            machO: nil,
            preferedLoadAddress: preferedLoadAddress
        )
    }

    public func rebaseTargetRuntimeOffset(
        for machO: MachOFile,
        preferedLoadAddress: UInt64
    ) -> UInt64? {
        _rebaseTargetRuntimeOffset(
            cache: nil,
            machO: machO,
            preferedLoadAddress: preferedLoadAddress
        )
    }

    // https://github.com/apple-oss-distributions/dyld/blob/d552c40cd1de105f0ec95008e0e0c0972de43456/common/MachOLayout.cpp#L2087
    /// Returns `nil` when the target lies below `preferedLoadAddress`.
    /// dyld wraps here, but a negative runtime offset cannot be returned as `UInt64`.
    private func _rebaseTargetRuntimeOffset(
        cache: DyldCache?,
        machO: MachOFile?,
        preferedLoadAddress: UInt64
    ) -> UInt64? {
        guard let rebase = fixupInfo.rebase else {
            return nil
        }

        let format = fixupInfo.pointerFormat
        switch fixupInfo {
        case .arm64e: fallthrough
        case .arm64e_userland: fallthrough
        case .arm64e_userland24: fallthrough
        case .arm64e_kernel: fallthrough
        case .arm64e_firmware:
            if rebase.isAuth {
                return numericCast(rebase.target)
            } else {
                let unpacked = rebase.unpackedTarget
                if [.arm64e, .arm64e_firmware].contains(format) {
                    return Self.runtimeOffset(
                        of: unpacked,
                        preferedLoadAddress: preferedLoadAddress
                    )
                }
                return unpacked
            }
        case ._64: fallthrough
        case ._64_offset:
            let unpacked = rebase.unpackedTarget
            if format == ._64 {
                return Self.runtimeOffset(
                    of: unpacked,
                    preferedLoadAddress: preferedLoadAddress
                )
            }
            return unpacked
        case ._64_kernel_cache: fallthrough
        case .x86_64_kernel_cache:
            return numericCast(rebase.target)
        case ._32: fallthrough
        case ._32_firmware:
            return Self.runtimeOffset(
                of: numericCast(rebase.target),
                preferedLoadAddress: preferedLoadAddress
            )
        case .arm64e_shared_cache:
            return numericCast(rebase.target)
        case .arm64e_segmented(let info): // FIXME: Check when new dylds are released.
            guard let machO else {
                return nil
            }
            let targetSegOffset: UInt32
            let targetSegIndex: UInt32

            switch info {
            case .rebase(let rebase):
                targetSegOffset = rebase.layout.targetSegOffset
                targetSegIndex = rebase.layout.targetSegIndex
            case .authRebase(let rebase):
                targetSegOffset = rebase.layout.targetSegOffset
                targetSegIndex = rebase.layout.targetSegIndex
            }
            guard let segment = machO.segments.element(at: numericCast(targetSegIndex)),
                  let target = segment.unslidAddress(atOffset: numericCast(targetSegOffset)) else {
                return nil
            }
            return Self.runtimeOffset(
                of: target,
                preferedLoadAddress: preferedLoadAddress
            )
        default:
            return nil
        }
    }

    private static func runtimeOffset(
        of target: UInt64,
        preferedLoadAddress: UInt64
    ) -> UInt64? {
        let (offset, overflow) = target.subtractingReportingOverflow(preferedLoadAddress)
        return overflow ? nil : offset
    }

    public func rebaseTargetRuntimeOffset(for machO: MachOFile) -> UInt64? {
        guard let preferredLoadAddress = machO.preferredLoadAddress else {
            return nil
        }
        return rebaseTargetRuntimeOffset(
            for: machO,
            preferedLoadAddress: preferredLoadAddress
        )
    }
}

extension DyldChainedFixupPointer {
    // https://github.com/apple-oss-distributions/dyld/blob/d552c40cd1de105f0ec95008e0e0c0972de43456/common/MachOLayout.cpp#L2139
    public func bindOrdinalAndAddend(
        for machO: MachOFile  // swiftlint:disable:this unused_parameter
    ) -> (ordinal: Int, addend: UInt64)? {
        guard let bind = fixupInfo.bind else {
            return nil
        }
        let ordinal: Int = bind.ordinal
        var addend: UInt64 = 0

        let format = fixupInfo.pointerFormat
        switch format {
        case .arm64e: fallthrough
        case .arm64e_userland: fallthrough
        case .arm64e_userland24: fallthrough
        case .arm64e_kernel: fallthrough
        case .arm64e_firmware:
            if !bind.isAuth {
                addend = bind.signExtendedAddend
            }
        case ._64: fallthrough
        case ._64_offset:
            addend = bind.addend
        case ._32:
            addend = bind.addend
        default:
            return nil
        }

        return (ordinal, addend)
    }
}
