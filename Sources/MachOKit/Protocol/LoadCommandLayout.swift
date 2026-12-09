//
//  LoadCommandLayout.swift
//
//
//  Created by p-x9 on 2026/12/10.
//
//

import Foundation

/// The C layout of a load command, which can swap its own byte order.
///
/// ``LoadCommandWrapper/swap()`` swaps its ``LayoutWrapper/layout`` through
/// this conformance, so the same implementation is used whether `swap()` is
/// called on a concrete wrapper or from generic code.
public protocol LoadCommandLayout {
    /// Swaps the byte order of `layout`.
    static func swap(_ layout: inout Self)
}

extension segment_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_segment_command(&layout, NXHostByteOrder())
    }
}

extension symtab_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_symtab_command(&layout, NXHostByteOrder())
    }
}

extension symseg_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_symseg_command(&layout, NXHostByteOrder())
    }
}

extension thread_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_thread_command(&layout, NXHostByteOrder())
    }
}

extension fvmlib_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_fvmlib_command(&layout, NXHostByteOrder())
    }
}

extension ident_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_ident_command(&layout, NXHostByteOrder())
    }
}

extension fvmfile_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_fvmfile_command(&layout, NXHostByteOrder())
    }
}

extension load_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_load_command(&layout, NXHostByteOrder())
    }
}

extension dysymtab_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_dysymtab_command(&layout, NXHostByteOrder())
    }
}

extension dylib_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_dylib_command(&layout, NXHostByteOrder())
    }
}

extension dylinker_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_dylinker_command(&layout, NXHostByteOrder())
    }
}

extension prebound_dylib_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_prebound_dylib_command(&layout, NXHostByteOrder())
    }
}

extension routines_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_routines_command(&layout, NXHostByteOrder())
    }
}

extension sub_framework_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_sub_framework_command(&layout, NXHostByteOrder())
    }
}

extension sub_umbrella_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_sub_umbrella_command(&layout, NXHostByteOrder())
    }
}

extension sub_client_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_sub_client_command(&layout, NXHostByteOrder())
    }
}

extension sub_library_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_sub_library_command(&layout, NXHostByteOrder())
    }
}

extension twolevel_hints_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_twolevel_hints_command(&layout, NXHostByteOrder())
    }
}

extension prebind_cksum_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_prebind_cksum_command(&layout, NXHostByteOrder())
    }
}

extension segment_command_64: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_segment_command_64(&layout, NXHostByteOrder())
    }
}

extension routines_command_64: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_routines_command_64(&layout, NXHostByteOrder())
    }
}

extension uuid_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_uuid_command(&layout, NXHostByteOrder())
    }
}

extension rpath_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_rpath_command(&layout, NXHostByteOrder())
    }
}

extension linkedit_data_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_linkedit_data_command(&layout, NXHostByteOrder())
    }
}

extension encryption_info_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_encryption_command(&layout, NXHostByteOrder())
    }
}

extension dyld_info_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_dyld_info_command(&layout, NXHostByteOrder())
    }
}

extension version_min_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_version_min_command(&layout, NXHostByteOrder())
    }
}

extension entry_point_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_entry_point_command(&layout, NXHostByteOrder())
    }
}

extension source_version_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_source_version_command(&layout, NXHostByteOrder())
    }
}

extension encryption_info_command_64: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_encryption_command_64(&layout, NXHostByteOrder())
    }
}

extension linker_option_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_linker_option_command(&layout, NXHostByteOrder())
    }
}

extension note_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_note_command(&layout, NXHostByteOrder())
    }
}

extension build_version_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_build_version_command(&layout, NXHostByteOrder())
    }
}

extension fileset_entry_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_fileset_entry_command(&layout, NXHostByteOrder())
    }
}

extension target_triple_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_target_triple_command(&layout, NXHostByteOrder())
    }
}

extension aot_metadata_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        swap_aot_metadata_command(&layout, NXHostByteOrder())
    }
}

extension dylib_use_command: LoadCommandLayout {
    public static func swap(_ layout: inout Self) {
        layout.cmd = layout.cmd.byteSwapped
        layout.cmdsize = layout.cmdsize.byteSwapped
        layout.nameoff = layout.nameoff.byteSwapped
        layout.marker = layout.marker.byteSwapped
        layout.current_version = layout.current_version.byteSwapped
        layout.compat_version = layout.compat_version.byteSwapped
        layout.flags = layout.flags.byteSwapped
    }
}

public func swap_target_triple_command(
    _ dl: UnsafeMutablePointer<target_triple_command>!,
    _ target_byte_sex: NXByteOrder
) {
    dl.pointee.cmd = dl.pointee.cmd.byteSwapped
    dl.pointee.cmdsize = dl.pointee.cmdsize.byteSwapped
    dl.pointee.triple.offset = dl.pointee.triple.offset.byteSwapped
}

public func swap_aot_metadata_command(
    _ dl: UnsafeMutablePointer<aot_metadata_command>!,
    _ target_byte_sex: NXByteOrder
) {
    dl.pointee.cmd = dl.pointee.cmd.byteSwapped
    dl.pointee.cmdsize = dl.pointee.cmdsize.byteSwapped

    dl.pointee.x86_image_path_offset = dl.pointee.x86_image_path_offset.byteSwapped
    dl.pointee.x86_image_path_size = dl.pointee.x86_image_path_size.byteSwapped

    dl.pointee.fragment_offset = dl.pointee.fragment_offset.byteSwapped
    dl.pointee.fragment_count = dl.pointee.fragment_count.byteSwapped

    dl.pointee.x86_code_address = dl.pointee.x86_code_address.byteSwapped
    dl.pointee._field8 = dl.pointee._field8.byteSwapped
}
