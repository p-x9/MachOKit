import XCTest
@testable import MachOKit

final class ClassicBindingTests: XCTestCase {
    func testIndirectSymbolCountsUseSectionPointerWidth() {
        var layout32 = section()
        layout32.flags = UInt32(S_NON_LAZY_SYMBOL_POINTERS)
        layout32.size = 8
        XCTAssertEqual(Section(layout: layout32).numberOfIndirectSymbols, 2)

        var layout64 = section_64()
        layout64.flags = UInt32(S_NON_LAZY_SYMBOL_POINTERS)
        layout64.size = 16
        XCTAssertEqual(Section64(layout: layout64).numberOfIndirectSymbols, 2)
    }

    func testLocalEntriesPreserveNonLazyPointerSlots() throws {
        let machO = try MachOFile(data: fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS)))
        XCTAssertEqual(machO.symbols.map(\.name), ["_foo"])
        XCTAssertEqual(machO.classicBindingSymbols?.map(\.address), [0x1_0000_1008])
    }

    func testAbsoluteEntriesPreserveStubSlots() throws {
        let stubs = UInt32(S_SYMBOL_STUBS | S_ATTR_SELF_MODIFYING_CODE)
        let data = fixture(flags: stubs, cpu: CPU_TYPE_I386, subtype: CPU_SUBTYPE_X86_ALL)
        XCTAssertEqual(try MachOFile(data: data).classicLazyBindingSymbols?.map(\.address), [0x1_0000_1005])
    }

    func testClassicLazyBindsSkipUnsupportedStubs() throws {
        // Like dyld, self-modifying stubs are bound only on i386 with 5-byte stubs.
        let stubs = UInt32(S_SYMBOL_STUBS | S_ATTR_SELF_MODIFYING_CODE)
        for data in [
            fixture(flags: stubs),
            fixture(flags: stubs, cpu: CPU_TYPE_I386, subtype: CPU_SUBTYPE_X86_ALL, stubSize: 6)
        ] {
            XCTAssertEqual(try MachOFile(data: data).classicLazyBindingSymbols?.count, 0)
        }
    }

    func testClassicBindsSkipSectionsOverflowingIndirectSymbols() throws {
        // dyld rejects a section that runs past the indirect symbol table.
        for count: UInt32 in [0, 1] {
            let pointers = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), indirectSymbolCount: count)
            XCTAssertEqual(try MachOFile(data: pointers).classicBindingSymbols?.count, 0, "\(count)")
            pointers.withUnsafeBytes { bytes in
                let image = MachOImage(ptr: bytes.baseAddress!.assumingMemoryBound(to: mach_header.self))
                XCTAssertEqual(image.classicBindingSymbols?.count, 0, "\(count)")
            }
            let lazy = fixture(flags: UInt32(S_LAZY_SYMBOL_POINTERS), indirectSymbolCount: count)
            XCTAssertEqual(try MachOFile(data: lazy).classicLazyBindingSymbols?.count, 0, "\(count)")
        }
    }

    func testExternalRelocationAddendsFollowRelocationType() throws {
        func binds(record: UInt64, slot: UInt64, fileType: UInt32 = UInt32(MH_BUNDLE)) throws -> [Int] {
            var data = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), localCount: 2, fileType: fileType)
            withUnsafeBytes(of: record) { data.replaceSubrange(0x2fe8 ..< 0x2ff0, with: $0) }
            // The external relocation targets __DATA + 0x20 (file offset 0x1020).
            withUnsafeBytes(of: slot) { data.replaceSubrange(0x1020 ..< 0x1028, with: $0) }
            return try MachOFile(data: data).classicBindingSymbols?.map(\.addend) ?? []
        }
        // X86_64_RELOC_UNSIGNED, r_length 3: the slot holds the addend.
        XCTAssertEqual(try binds(record: 0x0e000000_00000020, slot: 0x10), [0x10, 0])
        // r_length 2 reads only the low 32 bits.
        XCTAssertEqual(try binds(record: 0x0c000000_00000020, slot: 0x1_00000010), [0x10, 0])
        // X86_64_RELOC_BRANCH outside kexts: no addend in the slot.
        XCTAssertEqual(try binds(record: 0x2e000000_00000020, slot: 0x10), [0, 0])
        // Kext branches (r_length 2, pc-relative) read a four-byte addend.
        // Kexts relocate from __TEXT, so __DATA + 0x20 is r_address 0x1020.
        let kext = UInt32(MH_KEXT_BUNDLE)
        XCTAssertEqual(try binds(record: 0x2d000000_00001020, slot: 0x1_00000010, fileType: kext), [0x10, 0])
        // A kext branch must be pc-relative with r_length 2.
        XCTAssertEqual(try binds(record: 0x2c000000_00001020, slot: 0x10, fileType: kext), [0, 0])
        XCTAssertEqual(try binds(record: 0x2f000000_00001020, slot: 0x10, fileType: kext), [0, 0])
    }

    func testClassicBindsFollowDyldFixupFormat() throws {
        // dyld uses classic binds only without opcode-based or chained fixups,
        // with no exception for kernel collections.
        for command in [LoadCommandType.dyldInfo, .dyldInfoOnly, .dyldChainedFixups] {
            let pointers = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), localCount: 2, fixupCommand: command)
            XCTAssertEqual(try MachOFile(data: pointers).classicBindingSymbols?.count, 0, "\(command)")
            // No external relocations here: MachOImage reads their addends at the
            // unslid address (#394), which would crash the test run on regression.
            let slots = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), fixupCommand: command)
            slots.withUnsafeBytes { bytes in
                let image = MachOImage(ptr: bytes.baseAddress!.assumingMemoryBound(to: mach_header.self))
                XCTAssertEqual(image.classicBindingSymbols?.count, 0, "\(command)")
            }
            let lazy = fixture(flags: UInt32(S_LAZY_SYMBOL_POINTERS), fixupCommand: command)
            XCTAssertEqual(try MachOFile(data: lazy).classicLazyBindingSymbols?.count, 0, "\(command)")
        }
        let fileset = fixture(
            flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS),
            fileType: UInt32(MH_FILESET),
            fixupCommand: .dyldChainedFixups
        )
        XCTAssertEqual(try MachOFile(data: fileset).classicBindingSymbols?.count, 0)
    }

    func testClassicBindsSkipPreloadImages() throws {
        let preload = UInt32(MH_PRELOAD)
        let pointers = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), localCount: 2, fileType: preload)
        XCTAssertEqual(try MachOFile(data: pointers).classicBindingSymbols?.count, 0)
        let lazy = fixture(flags: UInt32(S_LAZY_SYMBOL_POINTERS), fileType: preload)
        XCTAssertEqual(try MachOFile(data: lazy).classicLazyBindingSymbols?.count, 0)
    }

    func testClassicBindsAtKernelAddresses() throws {
        let base: UInt64 = 0xffffff80_00200000
        // Covers indirect slots, and checks that computing the external relocation base
        // no longer traps. The base itself is not asserted: external relocation records
        // are left out because their addends go through `fileOffset(of:)`, which still
        // reads `SegmentCommandProtocol.virtualMemoryAddress` as `Int`.
        let pointers = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), baseAddress: base)
        XCTAssertEqual(try MachOFile(data: pointers).classicBindingSymbols?.map(\.address), [UInt(base + 0x1008)])
        let lazy = fixture(flags: UInt32(S_LAZY_SYMBOL_POINTERS), baseAddress: base)
        XCTAssertEqual(try MachOFile(data: lazy).classicLazyBindingSymbols?.map(\.address), [UInt(base + 0x1008)])
    }

    func testSwappedLocalRelocations() throws {
        var header = mach_header()
        header.magic = UInt32(MH_CIGAM)
        header.filetype = UInt32(MH_OBJECT).byteSwapped
        header.ncmds = UInt32(1).byteSwapped
        header.sizeofcmds = UInt32(MemoryLayout<dysymtab_command>.size).byteSwapped

        var command = dysymtab_command()
        command.cmd = UInt32(LC_DYSYMTAB).byteSwapped
        command.cmdsize = header.sizeofcmds
        command.locreloff = UInt32(MemoryLayout.size(ofValue: header) + MemoryLayout.size(ofValue: command)).byteSwapped
        command.nlocrel = UInt32(1).byteSwapped

        var data = withUnsafeBytes(of: header) { Data($0) }
        withUnsafeBytes(of: command) { data.append(contentsOf: $0) }
        data.append(contentsOf: [0, 0, 0, 0x10, 0, 0, 0, 0])
        let file = try MachOFile(data: data)
        XCTAssertEqual(file.localRelocations?.first?.generalInfo(for: .any)?.r_address, 0x10)
    }

    func testLocalRelocations() throws {
        func check<M: MachORepresentable>(_ machO: M) {
            let cpu = machO.header.cpuType ?? .any
            let local = machO.localRelocations?.map { $0.generalInfo(for: cpu) }
            let external = machO.externalRelocations?.map { $0.generalInfo(for: cpu) }
            XCTAssertEqual(local?.map { $0?.r_address }, [0x10, 0x18])
            XCTAssertEqual(local?.map { $0?.sectionOrdinal }, [1, 1])
            XCTAssertEqual(local?.map { $0?.length }, [.quad, .quad])
            XCTAssertEqual(external?.map { $0?.r_address }, [0x20])
            XCTAssertEqual(external?.map { $0?.symbolIndex }, [0])
            XCTAssertEqual(external?.map { $0?.length }, [.quad])
        }
        let data = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), localCount: 2)
        check(try MachOFile(data: data))
        data.withUnsafeBytes { bytes in
            check(MachOImage(ptr: bytes.baseAddress!.assumingMemoryBound(to: mach_header.self)))
        }
    }

    func testRelocationFormatDependsOnCPU() {
        let relocation = Relocation(rawValue: 0x06000000_a4000010)
        XCTAssertTrue(relocation.isScattered(for: .i386))
        XCTAssertFalse(relocation.isScattered(for: .x86_64))
        XCTAssertFalse(relocation.isScattered(for: .arm64))
        guard case .scattered = relocation.info(for: .any),
              case let .scattered(scattered) = relocation.info(for: .i386),
              case let .general(general) = relocation.info(for: .x86_64) else {
            return XCTFail("Expected different relocation formats for the same record")
        }
        XCTAssertEqual(scattered.layout.r_address, 0x10)
        XCTAssertEqual(general.layout.r_address, Int32(bitPattern: 0xa4000010))
    }

    private func i386Fixture(stubFlags: UInt32, stubSize: UInt32) -> Data {
        var data = Data(count: 0x2000)
        var offset = 0
        func append<T>(_ value: T) {
            withUnsafeBytes(of: value) {
                data.replaceSubrange(offset ..< offset + $0.count, with: $0)
                offset += $0.count
            }
        }
        var header = mach_header()
        header.magic = UInt32(MH_MAGIC)
        header.cputype = CPU_TYPE_I386
        header.filetype = UInt32(MH_EXECUTE)
        header.ncmds = 3
        header.sizeofcmds = UInt32(2 * MemoryLayout<segment_command>.size + MemoryLayout<dysymtab_command>.size)
        header.sizeofcmds += UInt32(MemoryLayout<section>.size)
        append(header)
        for (index, name) in ["__TEXT", "__LINKEDIT"].enumerated() {
            var segment = segment_command()
            segment.cmd = UInt32(LC_SEGMENT)
            segment.cmdsize = UInt32(MemoryLayout<segment_command>.size)
            withUnsafeMutableBytes(of: &segment.segname) { $0.copyBytes(from: name.utf8) }
            segment.fileoff = UInt32(index * 0x1000)
            segment.vmaddr = segment.fileoff + 0x1000
            segment.vmsize = 0x1000
            segment.filesize = 0x1000
            segment.initprot = VM_PROT_READ | VM_PROT_EXECUTE
            if index == 0 {
                segment.nsects = 1
                segment.cmdsize += UInt32(MemoryLayout<section>.size)
            }
            append(segment)
            if index == 0 {
                var stubs = section()
                stubs.segname = segment.segname
                withUnsafeMutableBytes(of: &stubs.sectname) { $0.copyBytes(from: "__stubs".utf8) }
                stubs.offset = 0x400
                stubs.addr = segment.vmaddr + stubs.offset
                stubs.size = 2 * stubSize
                stubs.flags = stubFlags
                stubs.reserved2 = stubSize
                append(stubs)
            }
        }
        var command = dysymtab_command()
        command.cmd = UInt32(LC_DYSYMTAB)
        command.cmdsize = UInt32(MemoryLayout<dysymtab_command>.size)
        // i386 relocation tables can start on a four-byte boundary.
        command.locreloff = 0x1004
        command.nlocrel = 2
        command.extreloff = 0x1014
        command.nextrel = 1
        command.indirectsymoff = 0x101c
        command.nindirectsyms = 2
        append(command)
        offset = Int(command.locreloff)
        append(UInt64(0x04000001_00000300))
        append(UInt64(0x05000001_00000304)) // PC-relative
        append(UInt64(0x0c000000_00000308))
        append(UInt32(INDIRECT_SYMBOL_ABS))
        append(UInt32(INDIRECT_SYMBOL_LOCAL))
        return data
    }

    func testI386ExecutableLocalRebase() throws {
        let data = i386Fixture(stubFlags: UInt32(S_SYMBOL_STUBS | S_ATTR_SELF_MODIFYING_CODE), stubSize: 5)
        let file = try MachOFile(data: data)
        let rebases = file.classicRebases
        XCTAssertEqual(rebases.map { $0.address(in: file) }, [0x1300, 0x1304, 0x1405])
        XCTAssertEqual(rebases.map(\.type), [.text_absolute32, .text_absolute32, .pointer])
        XCTAssertEqual(rebases.map(\.size), [4, 4, 4])
        data.withUnsafeBytes { bytes in
            let image = MachOImage(ptr: bytes.baseAddress!.assumingMemoryBound(to: mach_header.self))
            let local = image.localRelocations?.map { $0.generalInfo(for: .i386) }
            XCTAssertEqual(local?.map { $0?.r_address }, [0x300, 0x304])
            XCTAssertEqual(local?.map { $0?.isRelocatedPCRelative }, [false, true])
            XCTAssertEqual(image.classicRebases.map { $0.address(in: image) }, [0x1300, 0x1304, 0x1405])
        }
    }

    func testClassicRebasesSkipUnsupportedStubs() throws {
        let flags = UInt32(S_SYMBOL_STUBS | S_ATTR_SELF_MODIFYING_CODE)
        for data in [
            i386Fixture(stubFlags: UInt32(S_SYMBOL_STUBS), stubSize: 5),
            i386Fixture(stubFlags: flags, stubSize: 6)
        ] {
            let file = try MachOFile(data: data)
            XCTAssertEqual(file.classicRebases.map { $0.address(in: file) }, [0x1300, 0x1304])
        }

        var data = fixture(flags: flags)
        withUnsafeBytes(of: UInt32(INDIRECT_SYMBOL_LOCAL)) {
            data.replaceSubrange(0x2044 ..< 0x2048, with: $0)
        }
        XCTAssertTrue(try MachOFile(data: data).classicRebases.isEmpty)
    }

    func testClassicRebasesUseLocalTableRegardlessOfExternBit() throws {
        let data = fixture(
            flags: UInt32(S_REGULAR),
            localCount: 2,
            firstRecord: 0x0e000000_00000010 // r_extern in the local relocation table
        )
        XCTAssertEqual(try MachOFile(data: data).classicRebases.map(\.segmentOffset), [0x10, 0x18])
    }

    func testClassicRebases() throws {
        let data = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), localCount: 2)
        let file = try MachOFile(data: data)
        let expected: [UInt?] = [0x1_0000_1010, 0x1_0000_1018, 0x1_0000_1000]
        XCTAssertEqual(file.classicRebases.map { $0.address(in: file) }, expected)
        XCTAssertEqual(file.classicRebases.map(\.size), [8, 8, 8])
        XCTAssertTrue(file.rebases.isEmpty)
        data.withUnsafeBytes { bytes in
            let image = MachOImage(ptr: bytes.baseAddress!.assumingMemoryBound(to: mach_header.self))
            XCTAssertEqual(image.classicRebases.map { $0.address(in: image) }, expected)
        }
    }

    func testClassicRebasesWithSignedKernelOffsets() throws {
        let data = fixture(
            flags: UInt32(S_REGULAR),
            localCount: 2,
            baseAddress: 0xffffff80_00200000,
            fileType: UInt32(MH_FILESET),
            firstRecord: 0x06000000_fffffff8
        )
        let file = try MachOFile(data: data)
        XCTAssertEqual(file.classicRebases.map { $0.address(in: file) }, [
            0xffffff80_00200ff8, 0xffffff80_00201018
        ])
    }

    func testMixedWidthKernelRelocations() throws {
        func rebases(
            _ type: UInt32,
            cpu: cpu_type_t = CPU_TYPE_X86_64,
            subtype: cpu_subtype_t = CPU_SUBTYPE_X86_64_ALL,
            loadDylinker: Bool = false
        ) throws -> [Rebase] {
            let data = fixture(
                flags: UInt32(S_REGULAR),
                localCount: 2,
                fileType: type,
                firstRecord: 0x04000000_00000010,
                cpu: cpu,
                subtype: subtype,
                loadDylinker: loadDylinker
            )
            return try MachOFile(data: data).classicRebases
        }

        // x86_64 kernel collections and static executables accept 32-bit local relocations.
        for type in [UInt32(MH_FILESET), UInt32(MH_EXECUTE)] {
            let mixed = try rebases(type)
            XCTAssertEqual(mixed.map(\.segmentOffset), [16, 24])
            XCTAssertEqual(mixed.map(\.size), [4, 8])
        }
        // Other architectures and dynamic executables skip them.
        let arm64 = try rebases(UInt32(MH_FILESET), cpu: CPU_TYPE_ARM64, subtype: CPU_SUBTYPE_ARM64_ALL)
        XCTAssertEqual(arm64.map(\.segmentOffset), [24])
        XCTAssertEqual(try rebases(UInt32(MH_EXECUTE), loadDylinker: true).map(\.segmentOffset), [24])
    }

    func testRebaseSizeFollowsType() {
        func size(_ type: RebaseType, _ is64BitPointer: Bool) -> Int {
            Rebase(type: type, segmentIndex: 0, segmentOffset: 0, is64BitPointer: is64BitPointer).size
        }
        XCTAssertEqual(size(.pointer, true), 8)
        XCTAssertEqual(size(.pointer, false), 4)
        XCTAssertEqual(size(.text_absolute32, true), 4)
        XCTAssertEqual(size(.text_pcrel32, true), 4)
    }

    func testMixedWidthKernelRebaseBoundsUseSlotSize() throws {
        func offsets(_ firstRecord: UInt64) throws -> [UInt] {
            let data = fixture(
                flags: UInt32(S_REGULAR),
                localCount: 2,
                fileType: UInt32(MH_FILESET),
                firstRecord: firstRecord
            )
            return try MachOFile(data: data).classicRebases.map(\.segmentOffset)
        }
        // Only four bytes remain in __DATA: a 32-bit slot fits, a 64-bit slot does not.
        XCTAssertEqual(try offsets(0x04000000_00000ffc), [0x18, 0xffc])
        XCTAssertEqual(try offsets(0x06000000_00000ffc), [0x18])
    }

    func testLocalRelocationBaseUsesPreferredLoadAddress() throws {
        func indices(_ fileType: UInt32, firstProtection: vm_prot_t) throws -> [Int] {
            let data = fixture(
                flags: UInt32(S_REGULAR),
                localCount: 2,
                fileType: fileType,
                leadingSegments: [("__FIRST", firstProtection), ("__TEXT", VM_PROT_READ)]
            )
            return try MachOFile(data: data).classicRebases.map(\.segmentIndex)
        }

        XCTAssertEqual(try indices(UInt32(MH_BUNDLE), firstProtection: 0), [1, 1])
        // Kexts use __TEXT even when an earlier segment is writable.
        XCTAssertEqual(try indices(UInt32(MH_KEXT_BUNDLE), firstProtection: VM_PROT_WRITE), [1, 1])
    }

    func testClassicRebasesFollowDyldFixupFormat() throws {
        func offsets(_ fileType: UInt32, _ command: LoadCommandType) throws -> [UInt] {
            let data = fixture(
                flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS),
                localCount: 2,
                fileType: fileType,
                fixupCommand: command
            )
            return try MachOFile(data: data).classicRebases.map(\.segmentOffset)
        }
        // dyld uses classic relocations only without opcode-based or chained fixups.
        for command in [LoadCommandType.dyldInfo, .dyldInfoOnly, .dyldChainedFixups] {
            XCTAssertEqual(try offsets(UInt32(MH_BUNDLE), command), [], "\(command)")
        }
        // Kernel collections can mix chained fixups with classic relocations.
        XCTAssertEqual(try offsets(UInt32(MH_FILESET), .dyldChainedFixups), [0x10, 0x18, 0])
    }

    func testClassicIndirectRebasesSkipAbsoluteSlots() throws {
        var data = fixture(flags: UInt32(S_LAZY_SYMBOL_POINTERS))
        let local = UInt32(INDIRECT_SYMBOL_LOCAL)
        withUnsafeBytes(of: local | UInt32(INDIRECT_SYMBOL_ABS)) {
            data.replaceSubrange(0x2040 ..< 0x2044, with: $0)
        }
        withUnsafeBytes(of: local) { data.replaceSubrange(0x2044 ..< 0x2048, with: $0) }
        let file = try MachOFile(data: data)
        XCTAssertEqual(file.classicRebases.map { $0.address(in: file) }, [0x1_0000_1008])
    }

    func testEmptyRelocations() throws {
        let data = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS))
        let file = try MachOFile(data: data)
        XCTAssertEqual(file.externalRelocations?.count, 0)
        XCTAssertEqual(file.localRelocations?.count, 0)
        data.withUnsafeBytes { bytes in
            let image = MachOImage(ptr: bytes.baseAddress!.assumingMemoryBound(to: mach_header.self))
            XCTAssertEqual(image.externalRelocations?.count, 0)
            XCTAssertEqual(image.localRelocations?.count, 0)
        }
    }

    func testLocalRelocationsOutsideLinkEdit() throws {
        let data = fixture(flags: UInt32(S_NON_LAZY_SYMBOL_POINTERS), localCount: 3)
        XCTAssertNil(try MachOFile(data: data).localRelocations)
        data.withUnsafeBytes { bytes in
            let image = MachOImage(ptr: bytes.baseAddress!.assumingMemoryBound(to: mach_header.self))
            XCTAssertNil(image.localRelocations)
        }
    }

    private func fixture(
        flags: UInt32,
        localCount: UInt32 = 0,
        baseAddress: UInt64 = 0x1_0000_0000,
        fileType: UInt32 = UInt32(MH_BUNDLE),
        firstRecord: UInt64 = 0x06000001_00000010,
        cpu: cpu_type_t = CPU_TYPE_X86_64,
        subtype: cpu_subtype_t = CPU_SUBTYPE_X86_64_ALL,
        loadDylinker: Bool = false,
        fixupCommand: LoadCommandType? = nil,
        stubSize: UInt32 = 5,
        indirectSymbolCount: UInt32 = 2,
        leadingSegments: [(String, vm_prot_t)] = [("__TEXT", VM_PROT_READ), ("__DATA", VM_PROT_READ | VM_PROT_WRITE)]
    ) -> Data {
        var data = Data(count: 0x3000)
        func store<T>(_ value: T, at offset: Int) {
            withUnsafeBytes(of: value) {
                data.replaceSubrange(offset ..< offset + $0.count, with: $0)
            }
        }

        let segmentSize = MemoryLayout<segment_command_64>.size
        let sectionSize = MemoryLayout<section_64>.size
        let symbolCommandSize = MemoryLayout<symtab_command>.size
        let dynamicSymbolCommandSize = MemoryLayout<dysymtab_command>.size

        var header = mach_header_64()
        header.magic = UInt32(MH_MAGIC_64)
        header.cputype = cpu
        header.cpusubtype = subtype
        header.filetype = fileType
        header.ncmds = 5
        header.sizeofcmds = UInt32(3 * segmentSize + sectionSize + symbolCommandSize + dynamicSymbolCommandSize)
        if loadDylinker {
            var command = dylinker_command()
            command.cmd = UInt32(LC_LOAD_DYLINKER)
            command.cmdsize = 32
            command.name.offset = UInt32(MemoryLayout<dylinker_command>.size)
            let offset = MemoryLayout<mach_header_64>.size + Int(header.sizeofcmds)
            store(command, at: offset)
            let path = "/usr/lib/dyld".utf8
            let start = offset + Int(command.name.offset)
            data.replaceSubrange(start ..< start + path.count, with: path)
            header.ncmds += 1
            header.sizeofcmds += command.cmdsize
        }
        if let fixupCommand {
            // An empty LC_DYLD_INFO(_ONLY) or LC_DYLD_CHAINED_FIXUPS only marks the fixup format.
            let size = fixupCommand == .dyldChainedFixups
                ? MemoryLayout<linkedit_data_command>.size
                : MemoryLayout<dyld_info_command>.size
            let offset = MemoryLayout<mach_header_64>.size + Int(header.sizeofcmds)
            store(fixupCommand.rawValue, at: offset)
            store(UInt32(size), at: offset + 4)
            header.ncmds += 1
            header.sizeofcmds += UInt32(size)
        }
        store(header, at: 0)

        var commandOffset = MemoryLayout<mach_header_64>.size
        let segments = leadingSegments + [("__LINKEDIT", VM_PROT_READ)]
        for (index, (name, protection)) in segments.enumerated() {
            var segment = segment_command_64()
            segment.cmd = UInt32(LC_SEGMENT_64)
            segment.cmdsize = UInt32(segmentSize + (index == 1 ? sectionSize : 0))
            withUnsafeMutableBytes(of: &segment.segname) { $0.copyBytes(from: name.utf8) }
            segment.vmaddr = baseAddress + UInt64(index * 0x1000)
            segment.vmsize = 0x1000
            segment.fileoff = UInt64(index * 0x1000)
            segment.filesize = 0x1000
            segment.initprot = protection
            segment.maxprot = segment.initprot
            segment.nsects = index == 1 ? 1 : 0
            store(segment, at: commandOffset)
            if index == 1 {
                let isStub = flags & UInt32(SECTION_TYPE) == UInt32(S_SYMBOL_STUBS)
                var layout = section_64()
                withUnsafeMutableBytes(of: &layout.segname) { $0.copyBytes(from: name.utf8) }
                let sectionName = isStub ? "__stubs" : "__nl_symbol_ptr"
                withUnsafeMutableBytes(of: &layout.sectname) { $0.copyBytes(from: sectionName.utf8) }
                layout.addr = segment.vmaddr
                layout.size = isStub ? UInt64(2 * stubSize) : 16
                layout.offset = UInt32(segment.fileoff)
                layout.flags = flags
                layout.reserved2 = isStub ? stubSize : 0
                store(layout, at: commandOffset + segmentSize)
                store(isStub ? UInt32(INDIRECT_SYMBOL_ABS) : UInt32(INDIRECT_SYMBOL_LOCAL), at: 0x2040)
            }
            commandOffset += Int(segment.cmdsize)
        }

        var symtab = symtab_command()
        symtab.cmd = UInt32(LC_SYMTAB)
        symtab.cmdsize = UInt32(symbolCommandSize)
        symtab.symoff = 0x2000
        symtab.nsyms = 1
        symtab.stroff = 0x2020
        symtab.strsize = 6
        store(symtab, at: commandOffset)

        var dysymtab = dysymtab_command()
        dysymtab.cmd = UInt32(LC_DYSYMTAB)
        dysymtab.cmdsize = UInt32(dynamicSymbolCommandSize)
        dysymtab.nundefsym = 1
        dysymtab.indirectsymoff = 0x2040
        dysymtab.nindirectsyms = indirectSymbolCount
        if localCount > 0 {
            dysymtab.locreloff = 0x2ff0
            dysymtab.nlocrel = localCount
            dysymtab.extreloff = 0x2fe8
            dysymtab.nextrel = 1
            store(UInt64(0x0e000000_00000020), at: 0x2fe8)
            store(firstRecord, at: 0x2ff0)
            store(UInt64(0x06000001_00000018), at: 0x2ff8)
        }
        store(dysymtab, at: commandOffset + symbolCommandSize)

        var symbol = nlist_64()
        symbol.n_un.n_strx = 1
        symbol.n_type = UInt8(N_UNDF | N_EXT)
        store(symbol, at: 0x2000)
        data.replaceSubrange(0x2020 ..< 0x2026, with: "\0_foo\0".utf8)
        return data
    }
}

private extension Relocation {
    func generalInfo(for cpu: CPUType) -> RelocationInfo? {
        guard case let .general(info) = info(for: cpu) else { return nil }
        return info
    }
}
