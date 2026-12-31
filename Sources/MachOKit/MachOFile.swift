//
//  MachOFile.swift
//
//
//  Created by p-x9 on 2023/12/04.
//
//

import Foundation
#if compiler(>=6.0) || (compiler(>=5.10) && hasFeature(AccessLevelOnImport))
internal import FileIO
internal import FileIOBinary
#else
@_implementationOnly import FileIO
@_implementationOnly import FileIOBinary
#endif

public class MachOFile: MachORepresentable {
    typealias File = MemoryMappedFile

    /// URL of the file actually loaded
    ///
    /// `nil` if this Mach-O file was not loaded from a file on disk.
    public let url: URL?

    private let _imagePath: String?

    let fileHandle: File
    let _fileHandleIdentity: FileHandleIdentityBox

    // Retain the cache to which `self` belongs
    private var _fullCache: FullDyldCache?
    private var _cache: DyldCache?

    private var _loadCommands: LoadCommands?

    /// A Boolean value that indicates whether the byte is swapped or not.
    ///
    /// True if the endianness of the currently running CPU is different from the endianness of the target MachO file.
    public private(set) var isSwapped: Bool

    public var is64Bit: Bool { header.magic.is64BitMach }
    public var headerSize: Int {
        is64Bit ? MemoryLayout<mach_header_64>.size : MemoryLayout<mach_header>.size
    }

    public let header: MachHeader

    /// File offset of header start
    public let headerStartOffset: Int

    /// File offset of header start (dyld cache file)
    public let headerStartOffsetInCache: Int

    /// File offset of load commands list start
    public var cmdsStartOffset: Int {
        headerStartOffset + headerStartOffsetInCache + headerSize
    }

    public var loadCommands: LoadCommands {
        if let _loadCommands { return _loadCommands }
        let data = try! fileHandle.readData(
            offset: cmdsStartOffset,
            length: numericCast(header.sizeofcmds)
        )

        let loadCommands = LoadCommands(
            data: data,
            numberOfCommands: numericCast(header.ncmds),
            isSwapped: isSwapped
        )
        _loadCommands = loadCommands
        return loadCommands
    }

    public convenience init(
        url: URL,
        headerStartOffset: Int = 0
    ) throws {
        try self.init(
            url: url,
            imagePath: nil,
            headerStartOffset: headerStartOffset,
            headerStartOffsetInCache: 0
        )
    }

    /// Creates a Mach-O file from a copy of `data` held in memory.
    ///
    /// ``url`` is `nil`. For a fat binary, pass the offset of the architecture
    /// to load as `headerStartOffset`.
    ///
    /// - Parameter imagePath: A logical path for the image, such as the path of
    ///   an entry inside an archive. If omitted, ``imagePath`` is the
    ///   `LC_ID_DYLIB` or `LC_ID_DYLINKER` name when present, and an empty
    ///   string otherwise.
    public convenience init(
        data: Data,
        imagePath: String? = nil,
        headerStartOffset: Int = 0
    ) throws {
        try self.init(
            url: nil,
            imagePath: imagePath,
            fileHandle: File(data: data),
            headerStartOffset: headerStartOffset,
            headerStartOffsetInCache: 0
        )
    }

    public convenience init(
        url: URL,
        imagePath: String? = nil,
        headerStartOffsetInCache: Int,
        cache: DyldCache
    ) throws {
        try self.init(
            url: url,
            imagePath: imagePath,
            fileHandle: cache.fileHandle,
            headerStartOffset: 0,
            headerStartOffsetInCache: headerStartOffsetInCache,
            cache: cache
        )
    }

    @available(*, deprecated, renamed: "init(url:imagePath:headerStartOffsetInCache:cache:)")
    public convenience init(
        url: URL,
        imagePath: String? = nil,
        headerStartOffsetInCache: Int
    ) throws {
        try self.init(
            url: url,
            imagePath: imagePath,
            headerStartOffset: 0,
            headerStartOffsetInCache: headerStartOffsetInCache
        )
    }

    package convenience init(
        url: URL,
        imagePath: String?,
        headerStartOffset: Int,
        headerStartOffsetInCache: Int
    ) throws {
        let fileHandle = try File.open(
            url: url,
            isWritable: false
        )
        try self.init(
            url: url,
            imagePath: imagePath,
            fileHandle: fileHandle,
            headerStartOffset: headerStartOffset,
            headerStartOffsetInCache: headerStartOffsetInCache
        )
    }

    private init(
        url: URL?,
        imagePath: String?,
        fileHandle: File,
        headerStartOffset: Int,
        headerStartOffsetInCache: Int,
        cache: DyldCache? = nil
    ) throws {
        self.url = url
        self._imagePath = imagePath
        self.fileHandle = fileHandle
        self._fileHandleIdentity = FileHandleIdentityStore.identity(
            for: fileHandle
        )
        self._cache = cache

        self.headerStartOffset = headerStartOffset
        self.headerStartOffsetInCache = headerStartOffsetInCache

        var header = try fileHandle.read(
            offset: headerStartOffset + headerStartOffsetInCache,
            as: MachHeader.self
        )

        guard let magic = header.magic else {
            throw MachOKitError.invalidMagic
        }

        let isSwapped = magic.isSwapped
        if isSwapped {
            swap_mach_header(&header.layout, NXHostByteOrder())
        }

        self.isSwapped = isSwapped
        self.header = header

        // `loadCommands` reads this range without throwing
        _ = try fileHandle.fileSlice(
            offset: cmdsStartOffset,
            length: numericCast(header.sizeofcmds)
        )
    }
}

extension MachOFile {
    /// The path representing this Mach-O file.
    ///
    /// - For executable binaries, this usually matches the file's ``url`` path.
    /// - For dynamic libraries, this may return the `LC_ID_DYLIB` or `LC_ID_DYLINKER` path embedded in the load commands.
    /// - If there is neither an embedded path nor a ``url``, this is an empty string.
    ///
    /// This property provides the logical path used by the system to identify the Mach-O image,
    /// which can differ from the actual file system location if the file is part of a dyld shared cache.
    public var imagePath: String {
        if let _imagePath { return _imagePath }
        if let idDylib = loadCommands.info(of: LoadCommand.idDylib) {
            return idDylib.dylib(in: self).name
        }
        if let idDylinker = loadCommands.info(of: LoadCommand.idDylinker) {
            return idDylinker.name(in: self)
        }
        return url?.path ?? ""
    }
}

extension MachOFile {
    public var endian: Endian {
        let hostIsLittleEndian = Endian.current == .little
        return hostIsLittleEndian
        ? (isSwapped ? .big : .little)
        : (isSwapped ? .little : .big)
    }
}

extension MachOFile {
    public var rpaths: [String] {
        loadCommands
            .compactMap { cmd in
                if case let .rpath(info) = cmd { info.path(in: self) } else { nil }
            }
    }
}

extension MachOFile {
    public var dependencies: [DependedDylib] {
        var dependencies = [DependedDylib]()
        for cmd in loadCommands {
            switch cmd {
            case let .loadDylib(cmd):
                var flags: DylibUseFlags = []
                if let dylibUseCmd = cmd.dylibUseCommand(in: self) {
                    flags = dylibUseCmd.flags
                }
                let lib = cmd.dylib(in: self)
                dependencies.append(.init(dylib: lib, type: .load, useFlags: flags))
            case let .loadWeakDylib(cmd):
                var flags: DylibUseFlags = []
                if let dylibUseCmd = cmd.dylibUseCommand(in: self) {
                    flags = dylibUseCmd.flags
                }
                let lib = cmd.dylib(in: self)
                dependencies.append(.init(dylib: lib, type: .weakLoad, useFlags: flags))
            case let .reexportDylib(cmd):
                let lib = cmd.dylib(in: self)
                dependencies.append(.init(dylib: lib, type: .reexport))
            case let .loadUpwardDylib(cmd):
                let lib = cmd.dylib(in: self)
                dependencies.append(.init(dylib: lib, type: .upwardLoad))
            case let .lazyLoadDylib(cmd):
                let lib = cmd.dylib(in: self)
                dependencies.append(.init(dylib: lib, type: .lazyLoad))
            default: continue
            }
        }
        return dependencies
    }
}

extension MachOFile {
    public var segments: [any SegmentCommandProtocol] {
        if is64Bit {
            return Array(loadCommands._uncheckedInfos(.segment64, as: SegmentCommand64.self))
        }
        return Array(loadCommands._uncheckedInfos(.segment, as: SegmentCommand.self))
    }

    public var segments64: AnySequence<SegmentCommand64> {
        AnySequence(loadCommands._uncheckedInfos(.segment64, as: SegmentCommand64.self))
    }

    public var segments32: AnySequence<SegmentCommand> {
        AnySequence(loadCommands._uncheckedInfos(.segment, as: SegmentCommand.self))
    }

    public var preferredLoadAddress: UInt64? {
        let loadCommands = self.loadCommands
        if let text = loadCommands._uncheckedInfos(.segment64, as: SegmentCommand64.self)
            .first(where: { $0.segname == SEG_TEXT }) {
            return text.vmaddr
        }
        if let text = loadCommands._uncheckedInfos(.segment, as: SegmentCommand.self)
            .first(where: { $0.segname == SEG_TEXT }) {
            return numericCast(text.vmaddr)
        }
        return nil
    }
}

extension MachOFile {
    public var sections64: [Section64] {
        segments64.map {
            $0.sections(in: self)
        }.flatMap { $0 }
    }

    public var sections32: [Section] {
        segments32.map {
            $0.sections(in: self)
        }.flatMap { $0 }
    }
}

extension MachOFile {
    public var symbols64: Symbols64? {
        guard is64Bit else {
            return nil
        }
        if let symtab = loadCommands.symtab {
            return Symbols64(
                machO: self,
                symtab: symtab
            )
        }
        return nil
    }

    public var symbols32: Symbols? {
        guard !is64Bit else {
            return nil
        }
        if let symtab = loadCommands.symtab {
            return Symbols(
                machO: self,
                symtab: symtab
            )
        }
        return nil
    }

    public typealias IndirectSymbols = DataSequence<IndirectSymbol>

    public var indirectSymbols: IndirectSymbols? {
        guard let dysymtab = loadCommands.dysymtab else { return nil }

        let offset: UInt64 = numericCast(dysymtab.indirectsymoff)
        let numberOfElements: Int = numericCast(dysymtab.nindirectsyms)

        guard var data = _readLinkEditData(
            offset: numericCast(offset),
            length: MemoryLayout<UInt32>.size * numberOfElements
        ) else { return nil }

        if isSwapped {
            data.withUnsafeMutableBytes {
                let buffer = $0.assumingMemoryBound(to: UInt32.self)
                for i in 0 ..< numberOfElements {
                    buffer[i] = buffer[i].byteSwapped
                }
            }
        }

        return .init(
            data: data,
            numberOfElements: numberOfElements
        )
    }
}

extension MachOFile {
    public var symbolStrings: Strings? {
        guard let symtab = loadCommands.symtab else {
            return nil
        }
        guard let fileSlice = _fileSliceForLinkEditData(
            offset: numericCast(symtab.stroff),
            length: numericCast(symtab.strsize)
        ) else { return nil }

        return .init(
            source: fileSlice,
            offset: numericCast(symtab.stroff),
            size: numericCast(symtab.strsize),
            isSwapped: isSwapped
        )
    }
}

extension MachOFile {
    /// Strings in `__TEXT, __cstring` section
    public var cStrings: Strings? {
        if is64Bit, let text = loadCommands.text64 {
            let cstrings = text.sections(in: self).first {
                $0.sectionName == "__cstring"
            }
            guard let cstrings else { return nil }
            return cstrings.strings(in: self)
        } else if let text = loadCommands.text {
            let cstrings = text.sections(in: self).first {
                $0.sectionName == "__cstring"
            }
            guard let cstrings else { return nil }
            return cstrings.strings(in: self)
        }
        return nil
    }

    public var allCStringTables: [Strings] {
        let sections: [any SectionProtocol]
        if is64Bit {
            let segments = loadCommands.infos(of: LoadCommand.segment64)
            sections = segments.flatMap {
                $0.sections(in: self)
            }
        } else {
            let segments = loadCommands.infos(of: LoadCommand.segment)
            sections = segments.flatMap {
                $0.sections(in: self)
            }
        }

        return sections.reduce(into: []) { partialResult, section in
            if let strings = section.strings(in: self) {
                partialResult += [strings]
            }
        }
    }

    /// All strings in `__TEXT` segment
    public var allCStrings: [String] {
        allCStringTables.flatMap { $0.map(\.string) }
    }

    public var uStrings: UTF16Strings? {
        guard let section = sections.first(where: {
            $0.sectionName == "__ustring"
        }) else { return nil }

        let offset = headerStartOffset + section.offset

        return .init(
            machO: self,
            offset: offset,
            size: section.size,
            isSwapped: isSwapped
        )
    }
}

extension MachOFile {
    public var rebaseOperations: RebaseOperations? {
        let info = loadCommands.info(of: LoadCommand.dyldInfo) ?? loadCommands.info(of: LoadCommand.dyldInfoOnly)
        guard let info else { return nil }
        return .init(machO: self, info: info.layout)
    }
}

extension MachOFile {
    public var bindOperations: BindOperations? {
        let info = loadCommands.info(of: LoadCommand.dyldInfo) ?? loadCommands.info(of: LoadCommand.dyldInfoOnly)
        guard let info else { return nil }
        return .init(
            machO: self,
            info: info.layout,
            kind: .normal
        )
    }

    public var weakBindOperations: BindOperations? {
        let info = loadCommands.info(of: LoadCommand.dyldInfo) ?? loadCommands.info(of: LoadCommand.dyldInfoOnly)
        guard let info else { return nil }
        return .init(
            machO: self,
            info: info.layout,
            kind: .weak
        )
    }

    public var lazyBindOperations: BindOperations? {
        let info = loadCommands.info(of: LoadCommand.dyldInfo) ?? loadCommands.info(of: LoadCommand.dyldInfoOnly)
        guard let info else { return nil }
        return .init(
            machO: self,
            info: info.layout,
            kind: .lazy
        )
    }
}

extension MachOFile {
    public var exportTrie: ExportTrie? {
        let ldVersion: Version? = {
            loadCommands.info(of: LoadCommand.buildVersion)?
                .tools(in: self)
                .first(where: { $0.tool == .ld })?
                .version
        }()

        let info = loadCommands.info(of: LoadCommand.dyldInfo) ?? loadCommands.info(of: LoadCommand.dyldInfoOnly)

        if let info {
            return .init(
                machO: self,
                info: info.layout,
                ldVersion: ldVersion
            )
        }

        guard let export = loadCommands.info(of: LoadCommand.dyldExportsTrie) else {
            return nil
        }

        return .init(
            machO: self,
            export: export.layout,
            ldVersion: ldVersion
        )
    }

    public var exportedSymbols: [ExportedSymbol] {
        guard let exportTrie else {
            return []
        }
        return exportTrie.exportedSymbols
    }
}

extension MachOFile {
    public var functionStarts: FunctionStarts? {
        guard let functionStarts = loadCommands.functionStarts,
              functionStarts.datasize > 0 else {
            return nil
        }

        if let text = loadCommands.text64 {
            return .init(
                machO: self,
                functionStarts: functionStarts.layout,
                text: text
            )
        } else if let text = loadCommands.text {
            return .init(
                machO: self,
                functionStarts: functionStarts.layout,
                text: text
            )
        }
        return nil
    }
}

extension MachOFile {
    public var dataInCode: AnyRandomAccessCollection<DataInCodeEntry>? {
        guard let dataInCode = loadCommands.dataInCode,
              dataInCode.datasize > 0 else {
            return nil
        }

        guard let data = _readLinkEditData(
            offset: numericCast(dataInCode.dataoff),
            length: numericCast(dataInCode.datasize)
        ) else { return nil }

        let entries: DataSequence<DataInCodeEntry> = .init(
            data: data,
            numberOfElements: numericCast(dataInCode.datasize) / DataInCodeEntry.layoutSize
        )

        if isSwapped {
            return AnyRandomAccessCollection(
                entries.lazy.map {
                    DataInCodeEntry(
                        layout: .init(
                            offset: $0.offset.byteSwapped,
                            length: $0.length.byteSwapped,
                            kind: $0.layout.kind.byteSwapped
                        )
                    )
                }
            )
        }

        return AnyRandomAccessCollection(entries)
    }
}

extension MachOFile {
    public var dyldChainedFixups: DyldChainedFixups? {
        guard let info = loadCommands.dyldChainedFixups else {
            return nil
        }
        guard let fileSlice = _fileSliceForLinkEditData(
            offset: numericCast(info.dataoff),
            length: numericCast(info.datasize)
        ) else { return nil }

        return .init(
            fileSlice: fileSlice,
            isSwapped: isSwapped
        )
    }
}

extension MachOFile {
    /// Dylibs described by `LC_LAZY_LOAD_DYLIB_INFO` commands.
    public var lazyLoadDylibs: [LazyLoadDylib] {
        loadCommands.lazyLoadDylibInfos.compactMap { command in
            guard command.datasize >= UInt32(LazyLoadDylib.layoutSize),
                  let data = _readLinkEditData(
                    offset: numericCast(command.dataoff),
                    length: LazyLoadDylib.layoutSize
                  ) else {
                return nil
            }
            guard let lazyLoad = LazyLoadDylib(
                data: data,
                dataOffset: numericCast(command.dataoff),
                dataSize: numericCast(command.datasize)
            ) else { return nil }
            return isSwapped ? lazyLoad.swapped : lazyLoad
        }
    }
}

extension MachOFile {
    public var externalRelocations: DataSequence<Relocation>? {
        guard let dysymtab = loadCommands.dysymtab else { return nil }
        return relocations(offset: dysymtab.extreloff, count: dysymtab.nextrel)
    }

    public var localRelocations: DataSequence<Relocation>? {
        guard let dysymtab = loadCommands.dysymtab else { return nil }
        return relocations(offset: dysymtab.locreloff, count: dysymtab.nlocrel)
    }

    private func relocations(offset: UInt32, count: UInt32) -> DataSequence<Relocation>? {
        // An empty table may have offset zero, outside __LINKEDIT.
        if count == 0 {
            return .init(data: Data(), numberOfElements: 0)
        }

        guard let offset = Int(exactly: offset),
              let numberOfElements = Int(exactly: count) else { return nil }
        let (length, overflow) = numberOfElements.multipliedReportingOverflow(
            by: MemoryLayout<Relocation>.stride
        )
        guard !overflow,
              var data = _readLinkEditData(offset: offset, length: length),
              data.count == length else { return nil }

        if isSwapped {
            data.withUnsafeMutableBytes {
                guard let baseAddress = $0.baseAddress else { return }
                let ptr = baseAddress
                    .assumingMemoryBound(to: relocation_info.self)
                swap_relocation_info(ptr, count, NXHostByteOrder())
            }
        }

        return .init(
            data: data,
            numberOfElements: numberOfElements
        )
    }

    public var classicBindingSymbols: [ClassicBindingSymbol]? {
        _classicBindingSymbols(
            addendLoader: { segment, address, size in
                // Zero-fill memory has no bytes in the file.
                guard let range = segment.fileBackedVirtualMemoryRange,
                      range.contains(address),
                      UInt64(size) <= range.upperBound - address,
                      let fileOffset = fileOffset(of: address),
                      let offset = Int(exactly: fileOffset) else {
                    return nil
                }
                let (start, overflow) = headerStartOffset
                    .addingReportingOverflow(offset)
                guard !overflow,
                      let data = try? fileHandle.readData(
                        offset: start,
                        length: size
                      ) else {
                    return nil
                }
                return data.withUnsafeBytes {
                    if size == 8 {
                        let value = $0.loadUnaligned(as: UInt64.self)
                        return isSwapped ? value.byteSwapped : value
                    } else {
                        let value = $0.loadUnaligned(as: UInt32.self)
                        return UInt64(isSwapped ? value.byteSwapped : value)
                    }
                }
            }
        )
    }
}

extension MachOFile {
    public var isEncrypted: Bool {
        if let encryptionInfo = loadCommands.encryptionInfo {
            return encryptionInfo.cryptid != 0
        }
        if let encryptionInfo = loadCommands.encryptionInfo64 {
            return encryptionInfo.cryptid != 0
        }
        return false
    }
}

extension MachOFile {
    public var codeSign: CodeSign? {
        guard let info = loadCommands.codeSignature else {
            return nil
        }
        guard let fileSlice = _fileSliceForLinkEditData(
            offset: numericCast(info.dataoff),
            length: numericCast(info.datasize)
        ) else { return nil }

        return .init(
            fileSlice: fileSlice
        )
    }
}

extension MachOFile {
    /// A Boolean value that indicates whether this machO file was loaded from dyld cache
    public var isLoadedFromDyldCache: Bool {
        headerStartOffsetInCache > 0
    }

    /// The `DyldCache` object associated with this Mach-O file, if available.
    ///
    /// This property attempts to lazily load the dyld cache based on the file URL.
    /// - If `_cache` has already been set, that value is returned.
    /// - If `_fullCache` has already been set, the corresponding subcache for this file URL is returned.
    /// - Otherwise, this attempts to initialize a new `DyldCache` if this Mach-O was loaded
    ///   from a dyld shared cache and has a file URL.
    ///
    /// This is mainly used when the Mach-O file originates from a dyld shared cache and requires
    /// access to symbols, sections, or other data spread across subcaches.
    public var cache: DyldCache? {
        if let _cache { return _cache }
        guard let url else { return nil }
        if let _fullCache {
            return _fullCache.cache(for: url)
        }
        guard isLoadedFromDyldCache else { return nil }
        _cache = try? .init(url: url)
        return _cache
    }

    /// The `FullDyldCache` object associated with this Mach-O file, if available.
    ///
    /// This property attempts to lazily load the corresponding full dyld cache based on the file URL.
    /// - If `_fullCache` has already been set, that value is returned.
    /// - If `_cache` exists and its `_fullCache` is available, that is returned.
    /// - Otherwise, this tries to load a `FullDyldCache` from a path obtained by removing the last two path extensions of `url`
    ///   (`nil` if there is no file URL).
    ///
    /// This is primarily used when the Mach-O file originates from a dyld shared cache and data in other
    /// subcache files needs to be accessed.
    public var fullCache: FullDyldCache? {
        if let _fullCache { return _fullCache }
        if let _cache,
           let _fullCache = _cache._fullCache {
            return _fullCache
        }
        guard let url else { return nil }
        _fullCache = try? .init(
            url: url
                .deletingPathExtension()
                .deletingPathExtension()
        )
        _cache?._fullCache = _fullCache
        return _fullCache
    }
}

extension MachOFile {
    /// The cached or cheaply recoverable `DyldCache`, if one is already associated with this file.
    ///
    /// Unlike ``cache``, this property does not load a `FullDyldCache` or open a cache file.
    /// If `_fullCache` is already associated with this file, this may assemble a `DyldCache`
    /// wrapper from the existing file handles and preloaded headers.
    @_spi(Support)
    public var _cachedCache: DyldCache? {
        if let _cache { return _cache }
        if let _fullCache, let url {
            return _fullCache.cache(for: url)
        }
        return nil
    }

    /// The cached `FullDyldCache`, if one is already associated with this file.
    ///
    /// Unlike ``fullCache``, this property does not lazily create or load a full cache.
    @_spi(Support)
    public var _cachedFullCache: FullDyldCache? {
        _fullCache ?? _cache?._fullCache
    }
}

extension MachOFile {
    /// A copy of the whole backing buffer of a file created from `Data`,
    /// or `nil` for a file opened by URL.
    ///
    /// For a fat binary this is the entire buffer, so ``headerStartOffset`` still applies.
    @_spi(Support)
    public var backingData: Data? {
        guard url == nil else { return nil }
        return try? fileHandle.readData(
            offset: 0,
            length: fileHandle.size
        )
    }
}

extension MachOFile {
    /// Info.plist embedded in the MachO binary (__TEXT,__info_plist)
    public var embeddedInfoPlist: [String: Any]? {
        func plist(in section: any SectionProtocol) throws -> [String: Any]? {
            let offset = headerStartOffset + section.offset
            let data = try fileHandle.readData(
                offset: offset,
                length: section.size
            )
            guard let infoPlist = try? PropertyListSerialization.propertyList(
                from: data,
                format: nil
            ) else {
                return nil
            }
            return infoPlist as? [String: Any]
        }

        if let text = loadCommands.text64 {
            guard let __info_plist = text.sections(in: self).first(
                where: { $0.sectionName == "__info_plist" }
            ) else { return nil }
            return try? plist(in: __info_plist)
        } else if let text = loadCommands.text {
            guard let __info_plist = text.sections(in: self).first(
                where: { $0.sectionName == "__info_plist" }
            ) else { return nil }
            return try? plist(in: __info_plist)
        }
        return nil
    }
}

extension MachOFile {
    /// Returns a file slice for link-edit data described by a load command.
    ///
    /// For file-backed `MH_OBJECT` files, `__LINKEDIT` is not required.
    /// The range starts at `headerStartOffset + offset` and is checked against
    /// the backing file's bounds rather than a segment's bounds.
    /// For other files, the range must lie within `__LINKEDIT`. Data in a
    /// dyld cache may be resolved to a separate subcache file.
    ///
    /// - Parameters:
    ///   - offset: The file offset stored in the load command, such as
    ///     `symoff`, `stroff`, or `dataoff`; do not add `headerStartOffset`.
    ///   - length: The number of bytes to read.
    /// - Returns: A slice of the requested range, or `nil` if it cannot be resolved.
    internal func _fileSliceForLinkEditData(
        offset: Int,
        length: Int
    ) -> File.FileSlice? {
        guard offset >= 0, length >= 0 else { return nil }

        // MH_OBJECT has no __LINKEDIT segment. Its link-edit data offsets are
        // relative to the Mach-O header, including in an archive or fat file.
        if header.fileType == .object, !isLoadedFromDyldCache {
            let fileOffset = headerStartOffset + offset
            guard fileOffset >= 0,
                  fileOffset <= fileHandle.size,
                  length <= fileHandle.size - fileOffset else { return nil }
            return try? fileHandle.fileSlice(offset: fileOffset, length: length)
        }

        let linkedit: (any SegmentCommandProtocol)? = loadCommands.linkedit64 ?? loadCommands.linkedit

        guard let linkedit,
              let fileRange = linkedit.fileRange else {
            return nil
        }

        let (end, overflow) = offset.addingReportingOverflow(length)
        guard !overflow,
              fileRange.lowerBound <= UInt64(offset),
              UInt64(end) <= fileRange.upperBound else {
            return nil
        }

        if isLoadedFromDyldCache {
            return _fileSliceForCacheLinkEditData(
                offset: offset,
                length: length,
                linkedit: linkedit
            )
        }

        return try? fileHandle.fileSlice(
            offset: headerStartOffset + offset,
            length: length
        )
    }

    /// Returns a file slice for link-edit data of an image in a dyld cache.
    ///
    /// A cache image's `__LINKEDIT` may be in the subcache file that holds
    /// its header or in another one, such as `.dyldlinkedit`. Its `fileoff`
    /// and the link-edit offsets are offsets in the file that holds
    /// `__LINKEDIT`, which the load commands do not name.
    ///
    /// Like dyld's [`MachOLoaded::getLinkEditContent`](https://github.com/apple-oss-distributions/dyld/blob/fd8d0c4d52320ebf64db34f3cb280310d905c5ae/common/MachOLoaded.cpp#L416-L421),
    /// this resolves the data by VM address instead:
    /// `linkedit.vmaddr + (offset - linkedit.fileoff)`.
    /// Only distances cross between the two kinds of offset:
    /// - `offset - linkedit.fileoff` is a distance within `__LINKEDIT`.
    ///   It is the same in the file and in VM because the caller has checked
    ///   that the range lies within `filesize`.
    /// - A mapping translates VM addresses to file offsets linearly, so the
    ///   distance from the mapping start is the same in both, as long as the
    ///   range stays within one mapping.
    ///
    /// The subcache that holds the header is checked first, so a cache
    /// whose subcaches each hold their own `__LINKEDIT` needs no
    /// `FullDyldCache`.
    ///
    /// - Parameters:
    ///   - offset: The link-edit offset from the load command. It must lie
    ///     within `linkedit`'s file range.
    ///   - length: The number of bytes to read.
    ///   - linkedit: The image's `__LINKEDIT` segment.
    /// - Returns: A slice of the requested range, or `nil` if it cannot be resolved.
    ///   An empty range that starts at the end of a mapping is not contained in
    ///   any mapping, so it also returns `nil`.
    private func _fileSliceForCacheLinkEditData(
        offset: Int,
        length: Int,
        linkedit: any SegmentCommandProtocol
    ) -> File.FileSlice? {
        guard let offsetInLinkedit = UInt64(exactly: offset - linkedit.fileOffset),
              let length64 = UInt64(exactly: length),
              let address = linkedit.unslidAddress(atOffset: offsetInLinkedit) else {
            return nil
        }
        let (endAddress, endOverflow) = address.addingReportingOverflow(length64)
        guard !endOverflow else { return nil }
        let range = address..<endAddress

        // The subcache file that holds the header
        if let cache,
           let mapping = cache.mappingInfo(for: range) {
            guard let fileOffset = Int(
                exactly: mapping.fileOffset + (address - mapping.address)
            ) else {
                return nil
            }
            return try? fileHandle.fileSlice(
                offset: headerStartOffset + fileOffset,
                length: length
            )
        }

        // Another subcache file, such as `.dyldlinkedit`
        guard let fullCache,
              let mapping = fullCache.mappingInfo(for: range) else {
            return nil
        }
        let fileOffset = mapping.fileOffset + (address - mapping.address)
        guard let segment = fullCache.fileSegment(forFileOffset: fileOffset) else {
            return nil
        }
        return try? segment._file.fileSlice(
            offset: numericCast(fileOffset) - segment.offset,
            length: length
        )
    }

    /// Reads link-edit data from its file offset.
    ///
    /// For file-backed `MH_OBJECT` files, no `__LINKEDIT` segment is required.
    /// The range starts at `headerStartOffset + offset` and is checked against
    /// the backing file's bounds. For other files, it must lie within `__LINKEDIT`.
    ///
    /// The linkedit data in the machO file obtained from the dyld cache may be separated in a separate sub cache file.
    /// (e.g. dyld cache in iOS except Simulator)
    ///
    /// Link-edit data includes data described by the following load commands:
    ///   - symtab
    ///   - dysymtab
    ///   - linkedit_data_command
    ///   - exports trie
    ///
    /// - Parameters:
    ///   - offset: The file offset stored in the load command, such as
    ///     `symoff`, `stroff`, or `dataoff`; do not add `headerStartOffset`.
    ///   - length: The number of bytes to read.
    /// - Returns: The requested data, or `nil` if the range cannot be resolved or read.
    public func _readLinkEditData(
        offset: Int,
        length: Int
    ) -> Data? {
        guard let fileSlice = _fileSliceForLinkEditData(
            offset: offset,
            length: length
        ) else { return nil }
        return try? fileSlice.readAllData()
    }
}

extension MachOFile {
    // https://github.com/apple-oss-distributions/dyld/blob/d552c40cd1de105f0ec95008e0e0c0972de43456/common/MetadataVisitor.cpp#L262
    /// Resolves a chained rebase at a file offset relative to the Mach-O header.
    /// Returns the target's VM offset. For images in a dyld cache, the offset is
    /// relative to the start of the file represented by ``cache``, and the result
    /// is the target's unslid VM address.
    public func resolveRebase(at fileOffset: UInt64) -> UInt64? {
        if isLoadedFromDyldCache,
           let cache = self.cache {
            return cache.resolveRebase(at: fileOffset)
        }

        guard let chainedFixup = dyldChainedFixups,
              let pointer = chainedFixup.pointer(forFileOffset: fileOffset, in: self) else {
            return nil
        }

        return pointer.rebaseTargetRuntimeOffset(for: self)
    }

    /// Resolves a rebase using the same offsets as ``resolveRebase(at:)``.
    /// A zero-valued pointer slot returns `nil`.
    public func resolveOptionalRebase(at fileOffset: UInt64) -> UInt64? {
        if isLoadedFromDyldCache,
           let cache = self.cache {
            return cache.resolveOptionalRebase(at: fileOffset)
        }

        guard let chainedFixup = dyldChainedFixups,
              let pointer = chainedFixup.pointer(forFileOffset: fileOffset, in: self, skippingZeroValue: true) else {
            return nil
        }
        return pointer.rebaseTargetRuntimeOffset(for: self)
    }

    /// Resolves a chained bind at a file offset relative to the Mach-O header.
    /// For images with chained binds in a dyld cache, the offset is relative
    /// to the start of the file represented by ``cache``.
    public func resolveBind(
        at fileOffset: UInt64
    ) -> (DyldChainedImport, addend: UInt64)? {
        guard let chainedFixup = dyldChainedFixups,
              let pointer = chainedFixup.pointer(forFileOffset: fileOffset, in: self),
              let (ordinal, addend) = pointer.bindOrdinalAndAddend(for: self) else {
            return nil
        }

        let imports = chainedFixup.imports
        guard imports.indices.contains(ordinal) else { return nil }
        return (imports[ordinal], addend)
    }
}


extension MachOFile {
    /// Converts a raw virtual memory address (VM address) into a file offset within the Mach-O file.
    ///
    /// This method handles pointer authentication codes (PAC) and Objective-C tagged pointers,
    /// returning the corresponding offset within the file that contains the Mach-O header.
    /// It does **not** resolve addresses that rely on rebase or bind operations.
    ///
    /// - Note:
    ///   When the Mach-O file originates from a **dyld shared cache**, segments such as `__LINKEDIT` or `__DATA`
    ///   may reside in different subcache files. In such cases, this function returns `nil` if the address
    ///   does not belong to the current subcache file.
    ///
    /// - Parameter rawVMAddr: The raw virtual memory address to convert.
    /// - Returns: The file offset relative to the start of the file that contains the Mach-O header,
    ///   or `nil` if the address does not exist within this file.
    public func fileOffset(of rawVMAddr: UInt64) -> UInt64? {
        let vmaddr = stripPointerTags(of: rawVMAddr)
        if let cache {
            return cache.fileOffset(of: vmaddr)
        }
        if is64Bit {
            return _fileOffset(of: vmaddr, in: loadCommands._uncheckedInfos(.segment64, as: SegmentCommand64.self))
        } else {
            return _fileOffset(of: vmaddr, in: loadCommands._uncheckedInfos(.segment, as: SegmentCommand.self))
        }
    }

    @inline(__always)
    private func _fileOffset<Segments: Sequence>(
        of vmaddr: UInt64,
        in segments: Segments
    ) -> UInt64? where Segments.Element: SegmentCommandProtocol {
        for segment in segments {
            let segmentVMAddr = segment.virtualMemoryAddress
            if let range = segment.virtualMemoryRange,
               range.contains(vmaddr) {
                let (offset, overflow) = (vmaddr - segmentVMAddr)
                    .addingReportingOverflow(UInt64(segment.fileOffset))
                return overflow ? nil : offset
            }
            if vmaddr < segmentVMAddr,
               segment.segmentName == SEG_TEXT {
                return vmaddr
            }
        }
        return nil
    }
}
