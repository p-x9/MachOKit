//
//  Sequence+.swift
//
//
//  Created by p-x9 on 2023/12/11.
//  
//

import Foundation

extension Sequence {
    func element(at index: Int) -> Element? {
        guard index >= 0 else { return nil }
        var iterator = makeIterator()
        var currentIndex = 0
        while let element = iterator.next() {
            if currentIndex == index {
                return element
            }
            currentIndex += 1
        }
        return nil
    }
}

/// Bounds the `*_TIMES*` opcodes, whose repeat counts are otherwise unlimited.
///
/// Checks that all `count` pointers, starting at `segmentOffset` and `skip`
/// bytes apart, lie within the segment.
/// dyld rejects the stream once `segmentOffset > segmentSize - ptrSize`.
private func isPointerRunInSegment(
    segmentIndex: Int,
    segmentOffset: UInt64,
    count: UInt64,
    skip: UInt64 = 0,
    ptrSize: Int,
    segmentSizes: [UInt64]
) -> Bool {
    guard count > 0 else { return true }
    guard segmentSizes.indices.contains(segmentIndex) else { return false }

    // Offset of the last pointer, relative to `segmentOffset`
    var span: UInt64 = 0
    if count > 1 {
        let (stride, strideOverflow) = skip.addingReportingOverflow(UInt64(ptrSize))
        let (product, spanOverflow) = (count - 1).multipliedReportingOverflow(by: stride)
        guard !strideOverflow, !spanOverflow else { return false }
        span = product
    }

    let (last, lastOverflow) = segmentOffset.addingReportingOverflow(span)
    let (end, endOverflow) = last.addingReportingOverflow(UInt64(ptrSize))
    return !lastOverflow && !endOverflow && end <= segmentSizes[segmentIndex]
}

// https://opensource.apple.com/source/ld64/ld64-253.9/src/other/dyldinfo.cpp.auto.html
extension Sequence<BindOperation> {
    func bindings(
        is64Bit: Bool,
        segmentSizes: [UInt64]
    ) -> [BindingSymbol] {
        var symbolName = "??"
        var libraryOrdinal: Int = 0
        var bindType: BindType = .pointer
        var addend: Int64 = 0

        var segmentIndex: UInt = 0
        var segmentOffset: UInt64 = 0

        var bindings: [BindingSymbol] = []

        let ptrSize = is64Bit ? MemoryLayout<UInt64>.size : MemoryLayout<UInt32>.size

        var done = false
        for operation in self {
            if done { /*break*/ }

            switch operation {
            case .done:
                done = true

            case let .set_dylib_ordinal_imm(ordinal: ordinal):
                libraryOrdinal = ordinal

            case let .set_dylib_ordinal_uleb(ordinal: ordinal):
                libraryOrdinal = ordinal

            case let .set_dylib_special_imm(special: special):
                libraryOrdinal = Int(special.rawValue)

            case let .set_symbol_trailing_flags_imm(flags: _, symbol: symbol):
                symbolName = symbol

            case let .set_type_imm(type: type):
                bindType = type

            case let .set_addend_sleb(addend: value):
                addend = value

            case let .set_segment_and_offset_uleb(segment: segment, offset: offset):
                segmentIndex = segment
                segmentOffset = offset

            case let .add_addr_uleb(offset: offset):
                segmentOffset &+= offset

            case .do_bind:
                bindings.append(
                    .init(
                        type: bindType,
                        libraryOrdinal: libraryOrdinal,
                        segmentIndex: segmentIndex,
                        segmentOffset: segmentOffset,
                        addend: addend,
                        symbolName: symbolName
                    )
                )
                segmentOffset &+= UInt64(ptrSize)

            case let .do_bind_add_addr_uleb(offset: offset):
                bindings.append(
                    .init(
                        type: bindType,
                        libraryOrdinal: libraryOrdinal,
                        segmentIndex: segmentIndex,
                        segmentOffset: segmentOffset,
                        addend: addend,
                        symbolName: symbolName
                    )
                )
                segmentOffset &+= UInt64(ptrSize)
                segmentOffset &+= offset

            case let .do_bind_add_addr_imm_scaled(scale: scale):
                bindings.append(
                    .init(
                        type: bindType,
                        libraryOrdinal: libraryOrdinal,
                        segmentIndex: segmentIndex,
                        segmentOffset: segmentOffset,
                        addend: addend,
                        symbolName: symbolName
                    )
                )
                segmentOffset &+= (scale &+ 1) &* UInt64(ptrSize)

            case let .do_bind_uleb_times_skipping_uleb(count: count, skip: skip):
                guard isPointerRunInSegment(
                    segmentIndex: Int(clamping: segmentIndex),
                    segmentOffset: segmentOffset,
                    count: count,
                    skip: skip,
                    ptrSize: ptrSize,
                    segmentSizes: segmentSizes
                ) else { return bindings }
                for _ in 0..<count {
                    bindings.append(
                        .init(
                            type: bindType,
                            libraryOrdinal: libraryOrdinal,
                            segmentIndex: segmentIndex,
                            segmentOffset: segmentOffset,
                            addend: addend,
                            symbolName: symbolName
                        )
                    )
                    segmentOffset &+= skip &+ UInt64(ptrSize)
                }

            default: break
            }
        }
        return bindings
    }
}

extension Sequence<RebaseOperation> {
    func rebases(
        is64Bit: Bool,
        segmentSizes: [UInt64]
    ) -> [Rebase] {
        var rebaseType: RebaseType = .pointer
        var segmentIndex: Int = 0
        var segmentOffset: UInt64 = 0

        var rebases: [Rebase] = []

        let ptrSize = is64Bit ? MemoryLayout<UInt64>.size : MemoryLayout<UInt32>.size

        var done = false
        for operation in self {
            if done { break }

            switch operation {
            case .done:
                done = true

            case let .set_type_imm(type):
                rebaseType = type

            case let .set_segment_and_offset_uleb(segment: segment, offset: offset):
                segmentIndex = segment
                segmentOffset = offset

            case let .add_addr_uleb(offset: offset):
                segmentOffset &+= offset

            case let .add_addr_imm_scaled(scale: scale):
                segmentOffset &+= scale &* UInt64(ptrSize)

            case let .do_rebase_imm_times(count: count):
                guard isPointerRunInSegment(
                    segmentIndex: segmentIndex,
                    segmentOffset: segmentOffset,
                    count: count,
                    ptrSize: ptrSize,
                    segmentSizes: segmentSizes
                ) else { return rebases }
                for _ in 0..<count {
                    rebases.append(
                        .init(
                            type: rebaseType,
                            segmentIndex: segmentIndex,
                            segmentOffset: segmentOffset,
                            is64BitPointer: is64Bit
                        )
                    )
                    segmentOffset &+= UInt64(ptrSize)
                }

            case let .do_rebase_uleb_times(count: count):
                guard isPointerRunInSegment(
                    segmentIndex: segmentIndex,
                    segmentOffset: segmentOffset,
                    count: count,
                    ptrSize: ptrSize,
                    segmentSizes: segmentSizes
                ) else { return rebases }
                for _ in 0..<count {
                    rebases.append(
                        .init(
                            type: rebaseType,
                            segmentIndex: segmentIndex,
                            segmentOffset: segmentOffset,
                            is64BitPointer: is64Bit
                        )
                    )
                    segmentOffset &+= UInt64(ptrSize)
                }

            case let .do_rebase_add_addr_uleb(offset: offset):
                rebases.append(
                    .init(
                        type: rebaseType,
                        segmentIndex: segmentIndex,
                        segmentOffset: segmentOffset,
                        is64BitPointer: is64Bit
                    )
                )
                segmentOffset &+= offset
                segmentOffset &+= UInt64(ptrSize)

            case let .do_rebase_uleb_times_skipping_uleb(count: count, skip: skip):
                guard isPointerRunInSegment(
                    segmentIndex: segmentIndex,
                    segmentOffset: segmentOffset,
                    count: count,
                    skip: skip,
                    ptrSize: ptrSize,
                    segmentSizes: segmentSizes
                ) else { return rebases }
                for _ in 0..<count {
                    rebases.append(
                        .init(
                            type: rebaseType,
                            segmentIndex: segmentIndex,
                            segmentOffset: segmentOffset,
                            is64BitPointer: is64Bit
                        )
                    )
                    segmentOffset &+= skip &+ UInt64(ptrSize)
                }
            }
        }

        return rebases
    }
}

extension Sequence where Element == MachOFile.Symbol {
    func named(
        _ name: String,
        mangled: Bool = true
    ) -> [Element] {
        guard let nameC = name.cString(using: .utf8) else {
            return []
        }
        var results: [Element] = []
        for symbol in self {
            if strcmp(nameC, symbol.name) == 0 ||
                symbol.name.withCString({ strcmp(nameC, $0 + 1) == 0 }) {
                results.append(symbol)
            } else if !mangled,
                      let demangled = stdlib_demangleName(symbol.name),
                      strcmp(nameC, demangled) == 0 {
                results.append(symbol)
            }
        }
        return results
    }

    @available(*, deprecated, renamed: "named(_:mangled:)", message: "Please use a new function that returns as an array")
    @_disfavoredOverload
    func named(
        _ name: String,
        mangled: Bool = true
    ) -> Element? {
        named(name, mangled: mangled).first
    }
}

extension Sequence where Element == MachOImage.Symbol {
    // more faster
    func named(
        _ name: String,
        mangled: Bool = true
    ) -> [Element] {
        guard let nameC = name.cString(using: .utf8) else {
            return []
        }
        var results: [Element] = []
        for symbol in self {
            if strcmp(nameC, symbol.nameC) == 0 || strcmp(nameC, symbol.nameC + 1) == 0 {
                results.append(symbol)
            } else if !mangled,
                      let demangled = stdlib_demangleName(symbol.nameC),
                      strcmp(nameC, demangled) == 0 {
                results.append(symbol)
            }
        }
        return results
    }

    @available(*, deprecated, renamed: "named(_:mangled:)", message: "Please use a new function that returns as an array")
    @_disfavoredOverload
    func named(
        _ name: String,
        mangled: Bool = true
    ) -> Element? {
        named(name, mangled: mangled).first
    }
}

extension Sequence where Element == CodeSignCodeDirectory {
    public var bestHashTyped: CodeSignCodeDirectory? {
        self.max { lhs, rhs in
            lhs.hashType.priority < rhs.hashType.priority
        }
    }
}
