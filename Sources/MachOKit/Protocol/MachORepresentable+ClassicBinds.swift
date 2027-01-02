import Foundation

extension MachORepresentable {
    /// Whether dyld binds this image from external relocations and indirect symbols.
    ///
    /// dyld binds nothing in `MH_PRELOAD` images, and uses classic binds only
    /// when the image has neither opcode-based nor chained fixups.
    /// `MH_OBJECT` files are not linked yet, and ld64 dyldinfo does not accept them.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L4371-L4385)
    /// [ld64 dyldinfo implementation](https://github.com/apple-oss-distributions/ld64/blob/59a99ab60399c5e6c49e6945a9e1049c42b71135/src/other/dyldinfo.cpp#L227-L245)
    internal var _usesClassicBinds: Bool {
        header.fileType != .object && header.fileType != .preload &&
            !_hasOpcodeFixups && !_hasChainedFixupsLoadCommand
    }
}

extension MachORepresentable where IndirectSymbols.Index == Int {
    public var classicLazyBindingSymbols: [ClassicBindingSymbol]? {
        guard _usesClassicBinds else { return [] }
        // An empty table may have offset zero, which `indirectSymbols` cannot read.
        guard let dysymtab = loadCommands.dysymtab,
              dysymtab.nindirectsyms > 0 else {
            return []
        }
        guard let indirectSymbols else { return nil }

        var result: [ClassicBindingSymbol] = []

        let symbols = self.symbols
        let segments = self.segments.prefix { $0.segmentName != SEG_LINKEDIT }

        for section in sections {
            let type = section.flags.type
            let attributes = section.flags.attributes
            if type == .lazy_symbol_pointers {
                guard let range = _indirectSymbolRange(of: section, in: indirectSymbols) else {
                    continue
                }
                let indirectSymbols = indirectSymbols[range]
                for (i, indirectSymbol) in indirectSymbols.enumerated() {
                    guard let index = indirectSymbol.index,
                          0 <= index && index < symbols.count else {
                        continue
                    }
                    let pointerSize: UInt64 = is64Bit ? 8 : 4
                    guard let address = _classicBindAddress(
                        in: section,
                        slot: i,
                        size: pointerSize,
                        segments: segments
                    ) else {
                        continue
                    }
                    result.append(
                        .init(
                            type: .pointer,
                            address: address,
                            symbolIndex: index,
                            addend: 0
                        )
                    )
                }
            } else if type == .symbol_stubs,
                      attributes.contains(.self_modifying_code) {
                // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1203
                guard header.cpuType == .i386,
                      section.stubSize == 5,
                      let range = _indirectSymbolRange(of: section, in: indirectSymbols) else {
                    continue
                }
                let indirectSymbols = indirectSymbols[range]
                for (i, indirectSymbol) in indirectSymbols.enumerated() {
                    guard let index = indirectSymbol.index,
                          0 <= index && index < symbols.count else {
                        continue
                    }
                    guard let address = _classicBindAddress(
                        in: section,
                        slot: i,
                        size: 5,
                        segments: segments
                    ) else {
                        continue
                    }
                    result.append(
                        .init(
                            type: .pointer,
                            address: address,
                            symbolIndex: index,
                            addend: 0
                        )
                    )
                }
            }
        }

        return result
    }

    /// - Parameter addendLoader: Reads the addend of an external relocation from
    ///   its slot, zero-extended to 64 bits. The slot lies within `segment` and
    ///   is `size` bytes long, 4 or 8.
    internal func _classicBindingSymbols(
        addendLoader: (
            _ segment: any SegmentCommandProtocol,
            _ address: UInt64,
            _ size: Int
        ) -> UInt64?
    ) -> [ClassicBindingSymbol]? {
        guard _usesClassicBinds else { return [] }

        let loadCommands = self.loadCommands
        let segments = self.segments.prefix { $0.segmentName != SEG_LINKEDIT }

        guard let text: any SegmentCommandProtocol = loadCommands.text64 ?? loadCommands.text else {
            return nil
        }
        // https://github.com/apple-oss-distributions/ld64/blob/59a99ab60399c5e6c49e6945a9e1049c42b71135/src/other/dyldinfo.cpp#L2199
        // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1147-L1170
        // dyld searches only the segments before __LINKEDIT.
        // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1705
        // Use full-width addresses: kernel images live above Int.max.
        let extRelocBase: UInt64? = if header.flags.contains(.dylib_in_cache) {
            text.virtualMemoryRange?.lowerBound
        } else if header.cpuType == .x86_64 {
            if header.fileType == .kextBundle {
                text.virtualMemoryRange?.lowerBound
            } else {
                segments.first(
                    where: { $0.initialProtection.contains(.write) }
                )?.virtualMemoryRange?.lowerBound
            }
        } else { 0 }

        var result: [ClassicBindingSymbol] = []

        let symbols = self.symbols

        // An x86_64 image may have no writable segment. In that case only
        // external relocations lack a base; indirect symbols are independent.
        if let extRelocBase, let externalRelocations, let cpu = header.cpuType {
            for relocation in externalRelocations {
                guard case let .general(info) = relocation.info(for: cpu) else { continue }
                guard let symbolIndex = info.symbolIndex,
                      0 <= symbolIndex && symbolIndex < symbols.count else {
                    continue
                }
                guard let type = info.type(for: cpu) else { continue }
                // dyld adds r_address as a signed value.
                // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1749
                guard let address = extRelocBase.adding(signed: Int64(info.r_address)) else { continue }
                // Like dyld, a slot is 8 bytes for r_length 3 and 4 bytes, zero-extended, otherwise.
                // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1768
                let size = info.length == .quad ? 8 : 4
                guard let segment = _classicBindSegment(at: address, size: UInt64(size), in: segments) else {
                    continue
                }
                let symbol = symbols[AnyIndex(symbolIndex)]
                // dyld's forEachBind reads an addend from the slot for pointer
                // relocations (r_type 0 on every architecture). As built for the app
                // cache builder and dyld_info, it also accepts X86_64_RELOC_BRANCH in
                // x86_64 kexts (r_length 2, pc-relative) and reads a four-byte addend.
                // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1716-L1745
                var isKextBranch = false
                if header.fileType == .kextBundle, case .x86_64(.branch) = type {
                    isKextBranch = info.length == .long && info.isRelocatedPCRelative
                }
                var addend: Int64 = 0
                if info.layout.r_type == 0 || isKextBranch,
                   let value = addendLoader(segment, address, size) {
                    addend = Int64(bitPattern: value)
                }
                // In prebound images the slot already points at the symbol, so ld64
                // subtracts its prebound address. dyld does not.
                // https://github.com/apple-oss-distributions/ld64/blob/59a99ab60399c5e6c49e6945a9e1049c42b71135/src/other/dyldinfo.cpp#L2546-L2550
                if header.flags.contains(.prebound) {
                    addend &-= Int64(bitPattern: symbol.rawValue)
                }
                result.append(
                    .init(
                        type: .relocation(type),
                        address: address,
                        symbolIndex: symbolIndex,
                        addend: addend
                    )
                )
            }
        }

        if let indirectSymbols {
            let sections = sections.filter {
                $0.flags.type == .non_lazy_symbol_pointers
            }
            for section in sections {
                guard let range = _indirectSymbolRange(of: section, in: indirectSymbols) else {
                    continue
                }
                let indirectSymbols = indirectSymbols[range]
                for (i, indirectSymbol) in indirectSymbols.enumerated() {
                    guard let index = indirectSymbol.index,
                          0 <= index && index < symbols.count else {
                        continue
                    }
                    let pointerSize: UInt64 = is64Bit ? 8 : 4
                    guard let address = _classicBindAddress(
                        in: section,
                        slot: i,
                        size: pointerSize,
                        segments: segments
                    ) else {
                        continue
                    }
                    result.append(
                        .init(
                            type: .pointer,
                            address: address,
                            symbolIndex: index,
                            addend: 0
                        )
                    )
                }
            }
        }

        return result
    }

    /// Range of the indirect symbol table that `section` covers.
    ///
    /// Returns nil when the section runs past the end of the table, which dyld
    /// rejects as "section overflows indirect symbol table".
    private func _indirectSymbolRange(
        of section: any SectionProtocol,
        in indirectSymbols: IndirectSymbols
    ) -> Range<Int>? {
        guard let start = section.indirectSymbolIndex,
              let count = section.numberOfIndirectSymbols,
              start >= 0, count >= 0,
              start <= indirectSymbols.count,
              count <= indirectSymbols.count - start else {
            return nil
        }
        let lowerBound = indirectSymbols.index(indirectSymbols.startIndex, offsetBy: start)
        return lowerBound ..< lowerBound + count
    }

    /// Returns the unslid address of the `slot`-th entry of a section,
    /// or `nil` if no segment contains it.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1791)
    private func _classicBindAddress(
        in section: any SectionProtocol,
        slot: Int,
        size: UInt64,
        segments: ArraySlice<any SegmentCommandProtocol>
    ) -> UInt64? {
        let (address, overflow) = section.address
            .addingReportingOverflow(size * UInt64(slot))
        guard !overflow,
              _classicBindSegment(at: address, size: size, in: segments) != nil else {
            return nil
        }
        return address
    }

    /// Returns the segment that contains the whole slot.
    ///
    /// dyld rejects binds outside the segments before `__LINKEDIT`.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1113-L1123)
    private func _classicBindSegment(
        at address: UInt64,
        size: UInt64,
        in segments: ArraySlice<any SegmentCommandProtocol>
    ) -> (any SegmentCommandProtocol)? {
        segments.first {
            guard let range = $0.virtualMemoryRange else { return false }
            return range.contains(address) && size <= range.upperBound - address
        }
    }
}
