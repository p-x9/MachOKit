//
//  ObjCStub.swift
//  MachOKit
//

import Foundation

/// A decoded Objective-C message-send stub.
public struct ObjCStub: Sendable, Equatable {
    /// The raw stub entry and its decoded branch destination.
    public let stub: Stub

    /// The unslid virtual memory address of the selector-reference slot.
    ///
    /// This is `nil` when the selector-loading instructions are not recognized.
    public let selectorReference: UInt64?

    public init(stub: Stub, selectorReference: UInt64?) {
        self.stub = stub
        self.selectorReference = selectorReference
    }
}

extension ObjCStub {
    /// Resolves the selector reference and returns its selector name.
    public func selector(in machO: MachOFile) -> String? {
        guard let selectorReference else { return nil }
        if machO.isLoadedFromDyldCache {
            if let cache = machO.cache,
               let selector = selector(in: cache) {
                return selector
            }
            return nil
        }

        let pointerSize = machO.is64Bit
            ? MemoryLayout<UInt64>.size
            : MemoryLayout<UInt32>.size
        let referenceEnd = selectorReference + UInt64(pointerSize - 1)
        guard let relativeReferenceOffset = machO.fileOffset(of: selectorReference),
              machO.fileOffset(of: referenceEnd) != nil else {
            return nil
        }
        let referenceOffset = UInt64(machO.headerStartOffset) + relativeReferenceOffset
        let rawTarget: UInt64
        if machO.is64Bit {
            rawTarget = machO.fileHandle.read(offset: referenceOffset)
        } else {
            let value: UInt32 = machO.fileHandle.read(offset: referenceOffset)
            rawTarget = UInt64(value)
        }

        let target: UInt64
        if let rebased = machO.resolveRebase(at: relativeReferenceOffset),
           let preferredLoadAddress = machO.preferredLoadAddress {
            let (address, overflow) = preferredLoadAddress.addingReportingOverflow(rebased)
            guard !overflow else {
                return nil
            }
            target = address
        } else {
            target = rawTarget
        }

        guard let relativeStringOffset = machO.fileOffset(
            of: machO.stripPointerTags(of: target)
        ) else {
            return nil
        }
        let stringOffset = UInt64(machO.headerStartOffset) + relativeStringOffset
        return machO.fileHandle.readString(offset: stringOffset)
    }

    /// Resolves the loaded selector reference and returns its selector name.
    public func selector(in machO: MachOImage) -> String? {
        guard let selectorReference else { return nil }
        let pointerSize = machO.is64Bit
            ? MemoryLayout<UInt64>.size
            : MemoryLayout<UInt32>.size
        let referenceEnd = selectorReference + UInt64(pointerSize - 1)
        guard machO.contains(unslidAddress: selectorReference),
              machO.contains(unslidAddress: referenceEnd),
              let slide = machO.vmaddrSlide,
              let runtimeAddress = adding(slide, to: selectorReference),
              let reference = UnsafeRawPointer(bitPattern: UInt(runtimeAddress)) else {
            return nil
        }

        let target: UInt64
        if machO.is64Bit {
            target = reference.loadUnaligned(as: UInt64.self)
        } else {
            target = UInt64(reference.loadUnaligned(as: UInt32.self))
        }
        let targetAddress = machO.stripPointerTags(of: target)
        // dyld may replace a selector reference with a canonical selector
        // string in the shared cache, outside this Mach-O image.
        guard let pointer = UnsafePointer<CChar>(bitPattern: UInt(targetAddress)) else {
            return nil
        }
        return String(validatingUTF8: pointer)
    }
}

extension ObjCStub {
    private func selector(
        in cache: DyldCache
    ) -> String? {
        guard let selectorReference else { return nil }

        guard let located = try? cache.locateValue({
            $0.fileOffset(of: selectorReference)
        }) else { return nil }

        let cache = located.cache
        let referenceOffset = located.value

        guard let target = cache._resolveRebase(
                  at: referenceOffset,
                  skipsZeroValue: true
              ),
              let string = try? cache.locateValue({ $0.fileOffset(of: target) }) else {
            return nil
        }
        return string.cache.fileHandle.readString(offset: string.value)
    }

    private func adding(_ delta: Int, to address: UInt64) -> UInt64? {
        if delta >= 0 {
            let (result, overflow) = address.addingReportingOverflow(UInt64(delta))
            return overflow ? nil : result
        }
        let (result, overflow) = address.subtractingReportingOverflow(UInt64(delta.magnitude))
        return overflow ? nil : result
    }
}
