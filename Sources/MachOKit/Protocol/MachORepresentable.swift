//
//  MachORepresentable.swift
//
//
//  Created by p-x9 on 2023/12/13.
//
//

import Foundation

public protocol MachORepresentable {
    associatedtype LoadCommands: LoadCommandsProtocol
    associatedtype Symbol: SymbolProtocol
    associatedtype Symbols64: RandomAccessCollection<Symbol>
    associatedtype Symbols: RandomAccessCollection<Symbol>
    associatedtype IndirectSymbols: RandomAccessCollection<IndirectSymbol>
    associatedtype CFStrings32: RandomAccessCollection<CFString32>
    associatedtype CFStrings64: RandomAccessCollection<CFString64>
    associatedtype RebaseOperations: Sequence<RebaseOperation>
    associatedtype BindOperations: Sequence<BindOperation>
    associatedtype ExportTrie: Sequence<ExportTrieEntry>
    associatedtype Strings: StringTable<UTF8>
    associatedtype UTF16Strings: StringTable<UTF16>
    associatedtype FunctionStarts: Sequence<FunctionStart>
    associatedtype DataInCode: RandomAccessCollection<DataInCodeEntry>
    associatedtype DyldChainedFixups: DyldChainedFixupsProtocol
    associatedtype Relocations: RandomAccessCollection<Relocation>

    @available(*, deprecated, renamed: "Relocations")
    typealias ExternalRelocations = Relocations
    associatedtype CodeSign: CodeSignProtocol

    /// A boolean value that indicates whether MachO is a 64-bit architecture.
    var is64Bit: Bool { get }

    /// Size of MachO header. [byte]
    var headerSize: Int { get }

    /// MachO header
    var header: MachHeader { get }

    /// Sequence of load commands
    var loadCommands: LoadCommands { get }

    /// Byte Order of this binary
    var endian: Endian { get }

    /// List of runpaths
    var rpaths: [String] { get }
    /// List of depended dynamic libraries
    var dependencies: [DependedDylib] { get }

    /// List of segments
    var segments: [any SegmentCommandProtocol] { get }
    /// Sequence of 64-bit architecture segments
    var segments64: AnySequence<SegmentCommand64> { get }
    /// Sequence of 32-bit architecture segments
    var segments32: AnySequence<SegmentCommand> { get }

    /// The preferred unslid virtual address at which the Mach-O header is loaded.
    ///
    /// This is the virtual memory address of the `__TEXT` segment, or `nil` if that segment is absent.
    var preferredLoadAddress: UInt64? { get }

    /// List of sections in all segments
    var sections: [any SectionProtocol] { get }
    /// List of sections in 64-bit architecture segments
    var sections64: [Section64] { get }
    /// List of sections in 32-bit architecture segments
    var sections32: [Section] { get }

    /// Sequence of symbols
    var symbols: AnyRandomAccessCollection<Symbol> { get }
    /// Sequence of 64-bit architecture symbols
    var symbols64: Symbols64? { get }
    /// Sequence of 32-bit architecture symbols
    var symbols32: Symbols? { get }

    /// Sequence of Indirect symbols
    var indirectSymbols: IndirectSymbols? { get }

    /// Sequence of symbol strings.
    /// (symbol string table)
    var symbolStrings: Strings? { get }

    /// Sequence of strings in `__TEXT, __cstring` section
    var cStrings: Strings? { get }

    /// Sequence of all string tables in this MachO
    ///
    /// Symbol string table is not included.
    var allCStringTables: [Strings] { get }

    /// Sequence of all strings in this MachO
    ///
    /// Symbol strings is not included.
    var allCStrings: [String] { get }

    /// Sequence of utf16 strings in `__TEXT, __ustring` section
    var uStrings: UTF16Strings? { get }

    /// List of CFStrings in all segments
    var cfStrings: [any CFStringProtocol]? { get }
    /// List of CFStrings in 64-bit architecture segments
    var cfStrings64: CFStrings64? { get }
    /// List of CFStrings in 32-bit architecture segments
    var cfStrings32: CFStrings32? { get }

    /// Info.plist embedded in the MachO binary (__TEXT,__info_plist)
    var embeddedInfoPlist: [String: Any]? { get }

    /// Sequence of rebase operations
    var rebaseOperations: RebaseOperations? { get }

    /// Sequence of bind operations
    var bindOperations: BindOperations? { get }

    /// Sequence of weak bind operations
    var weakBindOperations: BindOperations? { get }

    /// Sequence of lazy bind operations
    var lazyBindOperations: BindOperations? { get }

    /// Sequence of export tries
    ///
    /// If LC_DYLD_INFO(LC_DYLD_INFO_ONLY) does not exist, look for LC_DYLD_EXPORTS_TRIE
    var exportTrie: ExportTrie? { get }

    /// List of export symbols
    ///
    /// It is obtained by parsing  ``exportTrie``
    var exportedSymbols: [ExportedSymbol] { get }

    /// List of binding symbols
    ///
    /// It is obtained by parsing  ``bindOperations``
    /// When this sequence is empty, it may be retrieved from ``dyldChainedFixups``
    var bindingSymbols: [BindingSymbol] { get }

    /// List of weak binding symbols
    ///
    /// It is obtained by parsing  ``weakBindOperations``
    var weakBindingSymbols: [BindingSymbol] { get }

    /// List of lazy binding symbols
    ///
    /// It is obtained by parsing  ``lazyBindOperations``
    var lazyBindingSymbols: [BindingSymbol] { get }

    /// List of rebases
    ///
    /// It is obtained by parsing  ``rebaseOperations``
    /// When this sequence is empty, it may be retrieved from ``dyldChainedFixups``
    var rebases: [Rebase] { get }

    /// Sequence of function starts
    var functionStarts: FunctionStarts? { get }

    /// Sequence of data in codes
    var dataInCode: DataInCode? { get }

    /// Chained fixup infos
    var dyldChainedFixups: DyldChainedFixups? { get }

    /// Sequence of external relocation infos
    var externalRelocations: Relocations? { get }

    /// Local relocation records from `LC_DYSYMTAB` (`locreloff` and `nlocrel`).
    var localRelocations: Relocations? { get }

    /// Classic rebase locations from local relocations and local indirect pointers.
    ///
    /// Like dyld, this is empty when the image uses `LC_DYLD_INFO(_ONLY)` (see ``rebases``)
    /// or chained fixups, except in kernel collections, which can mix chained fixups
    /// with classic relocations. Invalid records are skipped.
    ///
    /// dyld_info stopped printing classic fixups in dyld-1231.3, so the link
    /// points to dyld-1165.3.
    ///
    /// [ld64 dyldinfo implementation](https://github.com/apple-oss-distributions/ld64/blob/59a99ab60399c5e6c49e6945a9e1049c42b71135/src/other/dyldinfo.cpp#L2290-L2434)
    /// [dyld_info implementation](https://github.com/apple-oss-distributions/dyld/blob/a571176e8e00c47e95b95e3156820ebec0cbd5e6/other-tools/dyld_info.cpp#L877-L892)
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1033-L1145)
    var classicRebases: [Rebase] { get }

    /// Sequence of classic binding symbols
    ///
    /// It is retrieved from ``externalRelocations`` and ``indirectSymbols``.
    ///
    /// Like dyld, this is empty for `MH_PRELOAD` images and when the image uses
    /// `LC_DYLD_INFO(_ONLY)` (see ``bindingSymbols``) or chained fixups (see ``dyldChainedFixups``).
    ///
    /// dyld_info stopped printing classic fixups in dyld-1231.3, so the link
    /// points to dyld-1165.3.
    ///
    /// [ld64 dyldinfo implementation](https://github.com/apple-oss-distributions/ld64/blob/59a99ab60399c5e6c49e6945a9e1049c42b71135/src/other/dyldinfo.cpp#L2519-L2586)
    /// [dyld_info implementation](https://github.com/apple-oss-distributions/dyld/blob/a571176e8e00c47e95b95e3156820ebec0cbd5e6/other-tools/dyld_info.cpp#L896-L908)
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1702-L1800)
    var classicBindingSymbols: [ClassicBindingSymbol]? { get }

    /// Sequence of classic lazy binding symbols
    ///
    /// It is retrieved from ``indirectSymbols``.
    ///
    /// Like dyld, this is empty for `MH_PRELOAD` images and when the image uses
    /// `LC_DYLD_INFO(_ONLY)` (see ``lazyBindingSymbols``) or chained fixups (see ``dyldChainedFixups``).
    ///
    /// dyld_info stopped printing classic fixups in dyld-1231.3, so the link
    /// points to dyld-1165.3.
    ///
    /// [ld64 dyldinfo implementation](https://github.com/apple-oss-distributions/ld64/blob/59a99ab60399c5e6c49e6945a9e1049c42b71135/src/other/dyldinfo.cpp#L2590-L2641)
    /// [dyld_info implementation](https://github.com/apple-oss-distributions/dyld/blob/a571176e8e00c47e95b95e3156820ebec0cbd5e6/other-tools/dyld_info.cpp#L896-L908)
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1174-L1267)
    var classicLazyBindingSymbols: [ClassicBindingSymbol]? { get }

    /// Code sign infos
    var codeSign: CodeSign? { get }

    /// Expected file size of this mach-o
    ///
    /// segments information is used in the calculation.
    /// If this mach-o is read from a fat file or dyld cache, it will differ from the actual file size.
    var expectedMachOFileSize: Int? { get }

    /// Find the symbol closest to the address at the specified offset.
    ///
    /// Behaves almost identically to the `dladdr` function
    ///
    /// If sectionNumber is 0, search in all sections
    ///
    /// - Parameters:
    ///   - offset: Offset from start of mach header. See ``SymbolProtocol/offset``.
    ///   - sectionNumber: Section number to be searched.
    ///   - isGlobalOnly: If true, search only global symbols.
    /// - Returns: Closest symbol.
    func closestSymbol(
        at offset: Int,
        inSection sectionNumber: Int,
        isGlobalOnly: Bool
    ) -> Symbol?

    /// Find the symbols closest to the address at the specified offset.
    ///
    /// Different from ``closestSymbol(at:inSection:isGlobalOnly:)`` multiple symbols with the same offset may be found.
    ///
    /// If sectionNumber is 0, search in all sections
    ///
    /// - Parameters:
    ///   - offset: Offset from start of mach header. See ``SymbolProtocol/offset``.
    ///   - sectionNumber: Section number to be searched.
    ///   - isGlobalOnly: If true, search only global symbols.
    /// - Returns: Closest symbols.
    func closestSymbols(
        at offset: Int,
        inSection sectionNumber: Int,
        isGlobalOnly: Bool
    ) -> [Symbol]

    /// Find the symbol matching the specified offset.
    ///
    /// If sectionNumber is 0, search in all sections
    ///
    /// - Parameters:
    ///   - offset: Offset from start of mach header. See ``SymbolProtocol/offset``.
    ///   - sectionNumber: Section number to be searched.
    ///   - isGlobalOnly: If true, search only global symbols.
    /// - Returns: Matched symbol
    func symbol(
        for offset: Int,
        inSection sectionNumber: Int,
        isGlobalOnly: Bool
    ) -> Symbol?

    /// Find the symbols matching the specified offset.
    ///
    /// Different from ``symbol(for:inSection:isGlobalOnly:)``, multiple symbols with the same offset may be found.
    ///
    /// If sectionNumber is 0, search in all sections
    ///
    /// - Parameters:
    ///   - offset: Offset from start of mach header. See ``SymbolProtocol/offset``.
    ///   - sectionNumber: Section number to be searched.
    ///   - isGlobalOnly: If true, search only global symbols.
    /// - Returns: Matched symbols
    func symbols(
        for offset: Int,
        inSection sectionNumber: Int,
        isGlobalOnly: Bool
    ) -> [Symbol]

    /// Find the symbol matching the given name.
    /// - Parameters:
    ///   - name: Symbol name to find
    ///   - mangled: A boolean value that indicates whether the specified name is mangled with Swift
    /// - Returns: Matched symbols
    func symbols(named name: String, mangled: Bool) -> [Symbol]

    /// Find the symbol matching the given name
    /// Search only for symbols defined within this mach-o
    ///
    /// If sectionNumber is 0, search in all sections
    ///
    /// - Parameters:
    ///   - name: Symbol name to find
    ///   - mangled: A boolean value that indicates whether the specified name is mangled with Swift
    ///   - sectionNumber: Section number to be searched.
    ///   - isGlobalOnly: If true, search only global symbols.
    /// - Returns: Matched symbol
    func symbol(
        named name: String,
        mangled: Bool,
        inSection sectionNumber: Int,
        isGlobalOnly: Bool
    ) -> Symbol?

    /// Determines whether the specified unslid address is contained within any segment of the Mach-O binary.
    ///
    /// - Parameter address: The unslid address to check.
    /// - Returns: `true` if the address is within any segment; otherwise, `false`.
    func contains(unslidAddress address: UInt64) -> Bool

    /// Strips pointer authentication codes (PAC) and Objective-C tagged pointer bits from a raw virtual memory address.
    ///
    /// This method applies the appropriate architecture-specific bitmask to remove extra bits
    /// used for pointer authentication or tagged pointers, returning the "clean" virtual memory address.
    ///
    /// - Parameter rawVMAddr: The raw virtual memory address, potentially containing PAC or tagged pointer bits.
    /// - Returns: The virtual memory address with PAC and tagged pointer bits removed.
    func stripPointerTags(of rawVMAddr: UInt64) -> UInt64
}

extension MachORepresentable {
    public var segments: [any SegmentCommandProtocol] {
        if is64Bit {
            Array(segments64)
        } else {
            Array(segments32)
        }
    }

    public var segments64: AnySequence<SegmentCommand64> {
        loadCommands.infos(of: LoadCommand.segment64)
    }

    public var segments32: AnySequence<SegmentCommand> {
        loadCommands.infos(of: LoadCommand.segment)
    }

    public var preferredLoadAddress: UInt64? {
        if let text = loadCommands.text64 {
            text.vmaddr
        } else if let text = loadCommands.text {
            numericCast(text.vmaddr)
        } else {
            nil
        }
    }
}

extension MachORepresentable {
    public var sections: [any SectionProtocol] {
        if is64Bit {
            sections64
        } else {
            sections32
        }
    }
}

extension MachORepresentable {
    public var symbols: AnyRandomAccessCollection<Symbol> {
        if is64Bit, let symbols64 {
            AnyRandomAccessCollection(symbols64)
        } else if let symbols32 {
            AnyRandomAccessCollection(symbols32)
        } else {
            AnyRandomAccessCollection([])
        }
    }
}

extension MachORepresentable {
    public var cfStrings: [any CFStringProtocol]? {
        if is64Bit {
            cfStrings64?.map { $0 as (any CFStringProtocol) }
        } else {
            cfStrings32?.map { $0 as (any CFStringProtocol) }
        }
    }
}

extension MachORepresentable {
    public var bindingSymbols: [BindingSymbol] {
        guard let bindOperations else {
            return []
        }
        return bindOperations.bindings(is64Bit: is64Bit, segmentSizes: segmentSizes)
    }

    public var weakBindingSymbols: [BindingSymbol] {
        guard let weakBindOperations else {
            return []
        }
        return weakBindOperations.bindings(is64Bit: is64Bit, segmentSizes: segmentSizes)
    }

    public var lazyBindingSymbols: [BindingSymbol] {
        guard let lazyBindOperations else {
            return []
        }
        return lazyBindOperations.bindings(is64Bit: is64Bit, segmentSizes: segmentSizes)
    }

    public var rebases: [Rebase] {
        guard let rebaseOperations else {
            return []
        }
        return rebaseOperations.rebases(is64Bit: is64Bit, segmentSizes: segmentSizes)
    }

    /// Read from the layout directly, so that a `vmsize` beyond `Int.max` does not trap.
    private var segmentSizes: [UInt] {
        if is64Bit {
            segments64.map { UInt(truncatingIfNeeded: $0.layout.vmsize) }
        } else {
            segments32.map { UInt($0.layout.vmsize) }
        }
    }
}

extension MachORepresentable {
    public var expectedMachOFileSize: Int? {
        guard let segment = segments.max(
            by: { lhs, rhs in lhs.fileOffset < rhs.fileOffset }
        ) else { return nil }
        return segment.fileOffset + segment.fileSize
    }
}

extension MachORepresentable where Self == MachOFile {
    public func closestSymbol(
        at offset: Int,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false
    ) -> Symbol? {
        if is64Bit, let symbols64 {
            return _closestSymbol(
                in: self,
                at: offset,
                inSection: sectionNumber,
                isGlobalOnly: isGlobalOnly,
                symbols: symbols64
            )
        } else if let symbols32 {
            return _closestSymbol(
                in: self,
                at: offset,
                inSection: sectionNumber,
                isGlobalOnly: isGlobalOnly,
                symbols: symbols32
            )
        }
        return nil
    }

    public func closestSymbols(
        at offset: Int,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false
    ) -> [Symbol] {
        if is64Bit, let symbols64 {
            return _closestSymbols(
                in: self,
                at: offset,
                inSection: sectionNumber,
                isGlobalOnly: isGlobalOnly,
                symbols: symbols64
            )
        } else if let symbols32 {
            return _closestSymbols(
                in: self,
                at: offset,
                inSection: sectionNumber,
                isGlobalOnly: isGlobalOnly,
                symbols: symbols32
            )
        }
        return []
    }
}

extension MachORepresentable where Self == MachOImage {
    public func closestSymbol(
        at offset: Int,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false
    ) -> Symbol? {
        if is64Bit, let symbols64 {
            return _closestSymbol(
                in: self,
                at: offset,
                inSection: sectionNumber,
                isGlobalOnly: isGlobalOnly,
                symbols: symbols64
            )
        } else if let symbols32 {
            return _closestSymbol(
                in: self,
                at: offset,
                inSection: sectionNumber,
                isGlobalOnly: isGlobalOnly,
                symbols: symbols32
            )
        }
        return nil
    }

    public func closestSymbols(
        at offset: Int,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false
    ) -> [Symbol] {
        if is64Bit, let symbols64 {
            return _closestSymbols(
                in: self,
                at: offset,
                inSection: sectionNumber,
                isGlobalOnly: isGlobalOnly,
                symbols: symbols64
            )
        } else if let symbols32 {
            return _closestSymbols(
                in: self,
                at: offset,
                inSection: sectionNumber,
                isGlobalOnly: isGlobalOnly,
                symbols: symbols32
            )
        }
        return []
    }
}

// ref: https://github.com/apple-oss-distributions/dyld/blob/93bd81f9d7fcf004fcebcb66ec78983882b41e71/common/MachOLoaded.cpp#L606
@inline(__always)
private func _closestSymbol<MachO, Table>( // swiftlint:disable:this cyclomatic_complexity
    in machO: MachO,
    at offset: Int,
    inSection sectionNumber: Int,
    isGlobalOnly: Bool,
    symbols: Table
) -> MachO.Symbol? where MachO: MachORepresentable, Table: _SymbolTableProtocol<MachO.Symbol> {
    var bestIndex: Int?
    var bestOffset: Int?

    func updateBestSymbol(
        at index: Int,
        nlist: Table.WrappedNlist,
        requireNonStab: Bool,
        requireExternal: Bool
    ) {
        let flags = nlist.flags ?? .init(rawValue: 0)
        let symbolOffset = symbols.offset(of: nlist)

        guard flags.type == .sect,
              !requireNonStab || flags.stab == nil,
              symbolOffset <= offset,
              !requireExternal || flags.contains(.ext),
              sectionNumber == 0 || nlist.sectionNumber == sectionNumber else {
            return
        }
        if let bestOffset,
           bestOffset >= symbolOffset {
            return
        }
        bestIndex = index
        bestOffset = symbolOffset
    }

    if let dysym = machO.loadCommands.dysymtab {
        let globalStart: Int = numericCast(dysym.iextdefsym)
        let globalCount: Int = numericCast(dysym.nextdefsym)
        for i in globalStart ..< globalStart + globalCount {
            updateBestSymbol(
                at: i,
                nlist: symbols.wrappedNlist(at: i),
                requireNonStab: false,
                requireExternal: false
            )
        }
        if isGlobalOnly {
            guard let bestIndex else { return nil }
            return symbols.symbol(at: bestIndex, nlist: symbols.wrappedNlist(at: bestIndex))
        }

        let localStart: Int = numericCast(dysym.ilocalsym)
        let localCount: Int = numericCast(dysym.nlocalsym)
        for i in localStart ..< localStart + localCount {
            updateBestSymbol(
                at: i,
                nlist: symbols.wrappedNlist(at: i),
                requireNonStab: true,
                requireExternal: false
            )
        }
    } else {
        for i in symbols.indices {
            updateBestSymbol(
                at: i,
                nlist: symbols.wrappedNlist(at: i),
                requireNonStab: true,
                requireExternal: isGlobalOnly
            )
        }
    }

    guard let bestIndex else { return nil }
    return symbols.symbol(at: bestIndex, nlist: symbols.wrappedNlist(at: bestIndex))
}

@inline(__always)
private func _closestSymbols<MachO, Table>( // swiftlint:disable:this cyclomatic_complexity
    in machO: MachO,
    at offset: Int,
    inSection sectionNumber: Int,
    isGlobalOnly: Bool,
    symbols: Table
) -> [MachO.Symbol] where MachO: MachORepresentable, Table: _SymbolTableProtocol<MachO.Symbol> {
    var bestOffset: Int?
    var bestIndices: [Int] = []

    func updateBestSymbols(
        at index: Int,
        nlist: Table.WrappedNlist,
        requireNonStab: Bool,
        requireExternal: Bool
    ) {
        let flags = nlist.flags ?? .init(rawValue: 0)
        let symbolOffset = symbols.offset(of: nlist)

        guard flags.type == .sect,
              !requireNonStab || flags.stab == nil,
              symbolOffset <= offset,
              !requireExternal || flags.contains(.ext),
              sectionNumber == 0 || nlist.sectionNumber == sectionNumber else {
            return
        }
        if let currentBestOffset = bestOffset {
            if currentBestOffset > symbolOffset {
                return
            } else if currentBestOffset == symbolOffset {
                bestIndices.append(index)
            } else {
                bestOffset = symbolOffset
                bestIndices = [index]
            }
        } else {
            bestOffset = symbolOffset
            bestIndices = [index]
        }
    }

    if let dysym = machO.loadCommands.dysymtab {
        let globalStart: Int = numericCast(dysym.iextdefsym)
        let globalCount: Int = numericCast(dysym.nextdefsym)
        for i in globalStart ..< globalStart + globalCount {
            updateBestSymbols(
                at: i,
                nlist: symbols.wrappedNlist(at: i),
                requireNonStab: false,
                requireExternal: false
            )
        }
        if isGlobalOnly {
            return bestIndices.map {
                symbols.symbol(at: $0, nlist: symbols.wrappedNlist(at: $0))
            }
        }

        let localStart: Int = numericCast(dysym.ilocalsym)
        let localCount: Int = numericCast(dysym.nlocalsym)
        for i in localStart ..< localStart + localCount {
            updateBestSymbols(
                at: i,
                nlist: symbols.wrappedNlist(at: i),
                requireNonStab: true,
                requireExternal: false
            )
        }
    } else {
        for i in symbols.indices {
            updateBestSymbols(
                at: i,
                nlist: symbols.wrappedNlist(at: i),
                requireNonStab: true,
                requireExternal: isGlobalOnly
            )
        }
    }

    return bestIndices.map {
        symbols.symbol(at: $0, nlist: symbols.wrappedNlist(at: $0))
    }
}

extension MachORepresentable {
    public func symbol(
        for offset: Int,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false
    ) -> Symbol? {
        let best = closestSymbol(
            at: offset,
            inSection: sectionNumber,
            isGlobalOnly: isGlobalOnly
        )
        return best?.offset == offset ? best : nil
    }

    public func symbols(
        for offset: Int,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false
    ) -> [Symbol] {
        let best = closestSymbols(
            at: offset,
            inSection: sectionNumber,
            isGlobalOnly: isGlobalOnly
        )
        return best.first?.offset == offset ? best : []
    }
}

extension MachORepresentable where Symbol == MachOFile.Symbol {
    public func symbols(
        named name: String,
        mangled: Bool = true
    ) -> [Symbol] {
        if is64Bit, let symbols64 {
            return symbols64.named(name, mangled: mangled)
        } else if let symbols32 {
            return symbols32.named(name, mangled: mangled)
        }
        return []
    }

    public func symbol(
        named name: String,
        mangled: Bool = true,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false
    ) -> Symbol? {
        _symbol(
            named: name,
            inSection: sectionNumber,
            isGlobalOnly: isGlobalOnly,
            matchesName: { nameC, symbol in
                if strcmp(nameC, symbol.name) == 0 || strcmp(nameC, "_" + symbol.name) == 0 {
                    return true
                } else if !mangled, let demangled = stdlib_demangleName(symbol.name) {
                    return strcmp(nameC, demangled) == 0
                }
                return false
            }
        )
    }
}

extension MachORepresentable where Symbol == MachOImage.Symbol {
    public func symbols(
        named name: String,
        mangled: Bool = true
    ) -> [Symbol] {
        if is64Bit, let symbols64 {
            return symbols64.named(name, mangled: mangled)
        } else if let symbols32 {
            return symbols32.named(name, mangled: mangled)
        }
        return []
    }

    public func symbol(
        named name: String,
        mangled: Bool = true,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false
    ) -> Symbol? {
        _symbol(
            named: name,
            inSection: sectionNumber,
            isGlobalOnly: isGlobalOnly,
            matchesName: { nameC, symbol in
                if strcmp(nameC, symbol.nameC) == 0 || strcmp(nameC, symbol.nameC + 1) == 0 {
                    return true
                } else if !mangled, let demangled = stdlib_demangleName(symbol.nameC) {
                    return strcmp(nameC, demangled) == 0
                }
                return false
            }
        )
    }
}

extension MachORepresentable {
    private func _symbol(
        named name: String,
        inSection sectionNumber: Int = 0,
        isGlobalOnly: Bool = false,
        matchesName: ([CChar], Symbol) -> Bool
    ) -> Symbol? { // swiftlint:disable:this cyclomatic_complexity
        guard let nameC = name.cString(using: .utf8) else {
            return nil
        }

        let symbols = self.symbols
        var bestSymbol: Symbol?

        if let dysym = loadCommands.dysymtab {
            // find closest match in globals
            let globalStart: Int = numericCast(dysym.iextdefsym)
            let globalCount: Int = numericCast(dysym.nextdefsym)
            for i in globalStart ..< globalStart + globalCount {
                let symbol = symbols[AnyIndex(i)]
                let nlist = symbol.nlist
                let symbolSectionNumber = symbol.nlist.sectionNumber

                guard nlist.flags?.type == .sect,
                      sectionNumber == 0 || symbolSectionNumber == sectionNumber,
                      matchesName(nameC, symbol) else {
                    continue
                }
                bestSymbol = symbol
            }
            if isGlobalOnly { return bestSymbol }

            // find closest match in locals
            let localStart: Int = numericCast(dysym.ilocalsym)
            let localCount: Int = numericCast(dysym.nlocalsym)
            for i in localStart ..< localStart + localCount {
                let symbol = symbols[AnyIndex(i)]
                let nlist = symbol.nlist
                let symbolSectionNumber = symbol.nlist.sectionNumber

                guard nlist.flags?.type == .sect,
                      nlist.flags?.stab == nil,
                      sectionNumber == 0 || symbolSectionNumber == sectionNumber,
                      matchesName(nameC, symbol) else {
                    continue
                }
                bestSymbol = symbol
            }
        } else {
            // find closest match in locals
            for symbol in symbols {
                let nlist = symbol.nlist
                let symbolSectionNumber = symbol.nlist.sectionNumber
                guard nlist.flags?.type == .sect,
                      nlist.flags?.stab == nil,
                      sectionNumber == 0 || symbolSectionNumber == sectionNumber,
                      !isGlobalOnly || nlist.flags?.contains(.ext) ?? false,
                      matchesName(nameC, symbol) else {
                    continue
                }
                bestSymbol = symbol
            }
        }

        return bestSymbol
    }
}

extension MachORepresentable {
    /// Whether the image has `LC_DYLD_INFO` or `LC_DYLD_INFO_ONLY`.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOFile.cpp#L1491-L1494)
    internal var _hasOpcodeFixups: Bool {
        loadCommands.info(of: LoadCommand.dyldInfo) != nil ||
            loadCommands.info(of: LoadCommand.dyldInfoOnly) != nil
    }

    /// Whether the image has `LC_DYLD_CHAINED_FIXUPS`.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOFile.cpp#L1486-L1489)
    internal var _hasChainedFixupsLoadCommand: Bool {
        loadCommands.dyldChainedFixups != nil
    }

    /// Whether dyld binds this image from external relocations and indirect symbols.
    ///
    /// dyld binds nothing in `MH_PRELOAD` images, and uses classic binds only
    /// when the image has neither opcode-based nor chained fixups.
    ///
    /// [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L4371-L4385)
    internal var _usesClassicBinds: Bool {
        header.fileType != .preload &&
            !_hasOpcodeFixups && !_hasChainedFixupsLoadCommand
    }
}

extension MachORepresentable where IndirectSymbols.Index == Int {
    public var classicLazyBindingSymbols: [ClassicBindingSymbol]? {
        guard _usesClassicBinds else { return [] }
        guard let indirectSymbols else { return nil }

        var result: [ClassicBindingSymbol] = []

        let symbols = self.symbols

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
                    guard let address = _classicBindAddress(in: section, offset: pointerSize * UInt64(i)) else {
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
                    guard let address = _classicBindAddress(in: section, offset: 5 * UInt64(i)) else {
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

    internal func _classicBindingSymbols(
        addendLoader: (_ address: UInt64) -> Int64
    ) -> [ClassicBindingSymbol]? {
        guard _usesClassicBinds else { return [] }

        let loadCommands = self.loadCommands

        guard let text: any SegmentCommandProtocol = loadCommands.text64 ?? loadCommands.text else {
            return nil
        }
        // https://github.com/apple-oss-distributions/ld64/blob/59a99ab60399c5e6c49e6945a9e1049c42b71135/src/other/dyldinfo.cpp#L2199
        // Use full-width addresses: kernel images live above Int.max.
        let extRelocBase: UInt64? = if header.cpuType == .x86_64 {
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
        if let extRelocBase, let externalRelocations {
            for relocation in externalRelocations {
                // Preserve the high-bit check until bind addresses support signed offsets.
                guard case let .general(info) = relocation.info(for: .any) else { continue }
                guard let symbolIndex = info.symbolIndex,
                      0 <= symbolIndex && symbolIndex < symbols.count else {
                    continue
                }
                guard let cpu = header.cpuType,
                      let type = info.type(for: cpu) else {
                    continue
                }
                guard let offset = UInt64(exactly: info.r_address) else { continue }
                let (address, overflow) = extRelocBase.addingReportingOverflow(offset)
                guard !overflow, let bindAddress = UInt(exactly: address) else { continue }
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
                if info.layout.r_type == 0 || isKextBranch {
                    // Like dyld, read 8 bytes for r_length 3 and 4 bytes, zero-extended, otherwise.
                    // https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOAnalyzer.cpp#L1768
                    let raw = addendLoader(address)
                    addend = info.length == .quad ? raw : Int64(UInt32(truncatingIfNeeded: raw))
                }
                // In prebound images the slot already points at the symbol, so ld64
                // subtracts its prebound address. dyld does not.
                // https://github.com/apple-oss-distributions/ld64/blob/59a99ab60399c5e6c49e6945a9e1049c42b71135/src/other/dyldinfo.cpp#L2546-L2550
                if header.flags.contains(.prebound) {
                    addend -= numericCast(symbol.offset)
                }
                result.append(
                    .init(
                        type: .relocation(type),
                        address: bindAddress,
                        symbolIndex: symbolIndex,
                        addend: numericCast(addend)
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
                    guard let address = _classicBindAddress(in: section, offset: pointerSize * UInt64(i)) else {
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

    /// Returns the unslid address of a slot in a section, or `nil` if it cannot be represented.
    ///
    /// Reads the full-width `addr` so kernel addresses above `Int.max` do not trap.
    private func _classicBindAddress(in section: any SectionProtocol, offset: UInt64) -> UInt? {
        let start = (section as? Section64)?.layout.addr ?? UInt64(section.address)
        let (address, overflow) = start.addingReportingOverflow(offset)
        guard !overflow else { return nil }
        return UInt(exactly: address)
    }
}

extension MachORepresentable {
    public func contains(unslidAddress address: UInt64) -> Bool {
        if is64Bit {
            _contains(unslidAddress: address, in: segments64)
        } else {
            _contains(unslidAddress: address, in: segments32)
        }
    }
}

@inline(__always)
private func _contains<Segments: Sequence>(
    unslidAddress address: UInt64,
    in segments: Segments
) -> Bool where Segments.Element: SegmentCommandProtocol {
    for segment in segments {
        if segment.contains(unslidAddress: address) {
            return true
        }
    }
    return false
}

extension MachORepresentable {
    /// Bitmask to get a valid range of vmaddr from raw vmaddr
    ///
    /// | Arch | `MACH_VM_MAX_ADDRESS` | mask |
    /// |---------|------------------|----------|
    /// | **arm** | `0x80000000` | `0x7FFFFFFF` |
    /// | **arm64 (mac or driver)** | `0x00007FFFFE000000` | `0x00007FFFFFFFFFFF` |
    /// | **arm64 (other)** | `0x0000000FC0000000` | `0x0000000FFFFFFFFF` |
    /// | **i386** | `0x00007FFFFFE00000` | `0x00007FFFFFFFFFFF` |
    ///
    /// [xnu implementation](https://github.com/apple-oss-distributions/xnu/blob/8d741a5de7ff4191bf97d57b9f54c2f6d4a15585/osfmk/mach/arm/vm_param.h#L126)
    private var vmaddrMask: UInt64? {
        switch header.cpuType {
        case .i386:
            return 0xFFFFFFFF
        case .x86_64:
            return 0x00007FFFFFFFFFFF
        case .arm:
            return 0x7FFFFFFF
        case .arm64:
            if let platform = loadCommands.buildVersion?.platform {
                if [
                    .macOS,
                    .driverKit
                ].contains(platform) || isMacOS == true {
                    return 0x00007FFFFFFFFFFF
                } else {
                    return 0x0000000FFFFFFFFF
                }
            }
            return 0x0000000FFFFFFFFF // FIXME: fallback

        case .arm64_32:
            return 0x7FFFFFFF
        default:
            return nil
        }
    }

    public func stripPointerTags(of rawVMAddr: UInt64) -> UInt64 {
        var vmaddr = rawVMAddr
        if let vmaddrMask {
            vmaddr &= vmaddrMask // PAC & objc tagged pointer
        }
        // vmaddr &= ~3 // objc pointer union
        return vmaddr
    }
}

extension MachORepresentable {
    private var isMacOS: Bool? {
        let loadCommands = loadCommands
        if let platform = loadCommands.buildVersion?.platform  {
            return [
                .macOS,
                .macOSExclaveKit,
                .macOSExclaveCore,
                .macCatalyst
            ].contains(
                platform
            )
        }
        if loadCommands.versionMin(.versionMinMacosx) != nil {
            return true
        }

        if loadCommands.versionMin(.versionMinIphoneos) != nil ||
            loadCommands.versionMin(.versionMinWatchos) != nil ||
            loadCommands.versionMin(.versionMinTvos) != nil {
            return false
        }

        if header.isInDyldCache {
            if let machOFile = self as? MachOFile,
               let cache = machOFile.cache {
                return cache.header.platform == .macOS
            }
#if canImport(Darwin)
            if self is MachOImage,
               let cache = DyldCacheLoaded.current {
                return cache.header.platform == .macOS
            }
#endif
        }

        return nil
    }
}
