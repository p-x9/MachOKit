import Foundation

extension MachORepresentable {
    // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1033-L1145
    public var classicRebases: [Rebase] {
        guard let command = loadCommands.dysymtab,
              header.fileType != .object else {
            return []
        }
        // dyld processes classic relocations only when the image has neither
        // LC_DYLD_INFO(_ONLY) nor chained fixups. Kernel collections can mix
        // chained fixups with classic relocations.
        // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L934
        // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1024-L1031
        let hasDyldInfo = loadCommands.info(of: LoadCommand.dyldInfo) != nil ||
            loadCommands.info(of: LoadCommand.dyldInfoOnly) != nil
        guard !hasDyldInfo,
              loadCommands.dyldChainedFixups == nil || header.fileType == .fileset else {
            return []
        }
        let segments = self.segments.prefix { $0.segmentName != SEG_LINKEDIT }
        let cpu = header.cpuType
        let relocSize: RelocationLength = is64Bit ? .quad : .long
        let pointerSize: UInt64 = is64Bit ? 8 : 4

        // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOFile.cpp#L374-L381
        let isStaticExecutable = header.fileType == .execute &&
            !loadCommands.contains { $0.type == .loadDylinker }
        let signedOffsets = isStaticExecutable || header.fileType == .fileset
        // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOFile.cpp#L1451-L1458
        let usesClassicRelocationsInKernelCollection = cpu == .x86_64 && signedOffsets

        var result: [Rebase] = []

        // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L745-L748
        func appendRebase(at address: UInt64, is64BitPointer: Bool, fromRelocation: Bool) {
            for (index, segment) in segments.enumerated() {
                guard let range = segment.virtualMemoryRange, range.contains(address),
                      let offset = UInt(exactly: address - range.lowerBound) else { continue }
                let text = fromRelocation && cpu == .i386 && segment.initialProtection.contains(.execute)
                let rebase = Rebase(
                    type: text ? .text_absolute32 : .pointer,
                    segmentIndex: index,
                    segmentOffset: offset,
                    is64BitPointer: is64BitPointer
                )
                // Check the bounds with the slot's own width, which can be 32-bit in a 64-bit kernel collection.
                guard UInt64(rebase.size) <= range.upperBound - address else { continue }
                result.append(rebase)
                return
            }
        }

        if command.nlocrel > 0,
           let base = localRelocBaseAddress(in: segments),
           let localRelocations {
            var relocs: [RelocationInfo] = []
            relocs.reserveCapacity(localRelocations.count)
            for relocation in localRelocations {
                guard case let .general(info) = relocation.info(for: cpu ?? .any) else { continue }
                // dyld checks r_length and r_type here, regardless of r_extern and r_pcrel.
                // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1043-L1059
                guard info.layout.r_type == 0,
                      info.length == relocSize ||
                        (usesClassicRelocationsInKernelCollection && relocSize == .quad && info.length == .long)
                else { continue }
                relocs.append(info)
            }

            // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L5141-L5151
            relocs.sort { $0.layout.r_address < $1.layout.r_address }
            for info in relocs {
                let address: UInt64
                if signedOffsets && info.layout.r_address < 0 {
                    let magnitude = UInt64(info.layout.r_address.magnitude)
                    guard base >= magnitude else { continue }
                    address = base - magnitude
                } else {
                    let (value, overflow) = base.addingReportingOverflow(UInt64(UInt32(bitPattern: info.layout.r_address)))
                    guard !overflow else { continue }
                    address = value
                }
                appendRebase(at: address, is64BitPointer: info.length == .quad, fromRelocation: true)
            }
        }

        guard command.nindirectsyms > 0,
              let indirectSymbols else {
            return result
        }
        for section in sections {
            // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1201-L1225
            let elementSize: UInt64
            switch section.flags.type {
            case .non_lazy_symbol_pointers, .lazy_symbol_pointers:
                elementSize = pointerSize
            case .symbol_stubs:
                guard cpu == .i386,
                      section.flags.attributes.contains(.self_modifying_code),
                      let stubSize = section.stubSize, stubSize == 5 else { continue }
                elementSize = UInt64(stubSize)
            default:
                continue
            }
            guard let start = section.indirectSymbolIndex, start <= indirectSymbols.count,
                  let count = section.numberOfIndirectSymbols, count <= indirectSymbols.count - start else { continue }
            let address = (section as? Section64)?.layout.addr ?? UInt64(section.address)
            let first = indirectSymbols.index(indirectSymbols.startIndex, offsetBy: start)
            for (slot, symbol) in indirectSymbols[first...].prefix(count).enumerated() {
                guard symbol.isLocal, !symbol.isAbsolute else { continue }
                let (location, overflow) = address.addingReportingOverflow(UInt64(slot) * elementSize)
                guard !overflow else { continue }
                appendRebase(at: location, is64BitPointer: is64Bit, fromRelocation: false)
            }
        }
        return result
    }

    private func localRelocBaseAddress(
        in segments: ArraySlice<any SegmentCommandProtocol>
    ) -> UInt64? {
        if header.cpuType == .x86_64, header.fileType != .kextBundle,
           let writable = segments.first(where: { $0.initialProtection.contains(.write) }),
           let base = writable.virtualMemoryRange?.lowerBound {
            return base
        }
        // Resolve __TEXT by name instead of assuming its position in the segment list.
        return preferredLoadAddress
    }
}
