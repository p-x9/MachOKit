//
//  BindOperation.swift
//
//
//  Created by p-x9 on 2023/12/03.
//
//

import Foundation

public enum BindOperation: Sendable {
    /// BIND_OPCODE_DONE
    case done
    /// BIND_OPCODE_SET_DYLIB_ORDINAL_IMM
    case set_dylib_ordinal_imm(ordinal: Int)
    /// BIND_OPCODE_SET_DYLIB_ORDINAL_ULEB
    case set_dylib_ordinal_uleb(ordinal: Int)
    /// BIND_OPCODE_SET_DYLIB_SPECIAL_IMM
    case set_dylib_special_imm(special: BindSpecial)
    /// BIND_OPCODE_SET_SYMBOL_TRAILING_FLAGS_IMM
    case set_symbol_trailing_flags_imm(flags: UInt, symbol: String)
    /// BIND_OPCODE_SET_TYPE_IMM
    case set_type_imm(type: BindType)
    /// BIND_OPCODE_SET_ADDEND_SLEB
    case set_addend_sleb(addend: Int64)
    /// BIND_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB
    case set_segment_and_offset_uleb(segment: UInt, offset: UInt64)
    /// BIND_OPCODE_ADD_ADDR_ULEB
    case add_addr_uleb(offset: UInt64)
    /// BIND_OPCODE_DO_BIND
    case do_bind
    /// BIND_OPCODE_DO_BIND_ADD_ADDR_ULEB
    case do_bind_add_addr_uleb(offset: UInt64)
    /// BIND_OPCODE_DO_BIND_ADD_ADDR_IMM_SCALED
    case do_bind_add_addr_imm_scaled(scale: UInt64)
    /// BIND_OPCODE_DO_BIND_ULEB_TIMES_SKIPPING_ULEB
    case do_bind_uleb_times_skipping_uleb(count: UInt64, skip: UInt64)
    /// BIND_OPCODE_THREADED
    case threaded(BindSubOperation)
}

extension BindOperation {
    public var opcode: BindOpcode {
        switch self {
        case .done: .done
        case .set_dylib_ordinal_imm: .set_dylib_ordinal_imm
        case .set_dylib_ordinal_uleb: .set_dylib_ordinal_uleb
        case .set_dylib_special_imm: .set_dylib_special_imm
        case .set_symbol_trailing_flags_imm: .set_symbol_trailing_flags_imm
        case .set_type_imm: .set_type_imm
        case .set_addend_sleb: .set_addend_sleb
        case .set_segment_and_offset_uleb: .set_segment_and_offset_uleb
        case .add_addr_uleb: .add_addr_uleb
        case .do_bind: .do_bind
        case .do_bind_add_addr_uleb: .do_bind_add_addr_uleb
        case .do_bind_add_addr_imm_scaled: .do_bind_add_addr_imm_scaled
        case .do_bind_uleb_times_skipping_uleb: .do_bind_uleb_times_skipping_uleb
        case .threaded: .threaded
        }
    }
}

extension BindOperation: CustomStringConvertible {
    public var description: String {
        switch self {
        case .done:
            "\(opcode)"
        case .set_dylib_ordinal_imm(let ordinal):
            "\(opcode) ordinal: \(ordinal)"
        case .set_dylib_ordinal_uleb(let ordinal):
            "\(opcode) ordinal: \(ordinal)"
        case .set_dylib_special_imm(let special):
            "\(opcode) special: \(special)"
        case let .set_symbol_trailing_flags_imm(flags, symbol):
            "\(opcode) flags: \(flags), symbol: \(symbol)"
        case .set_type_imm(let type):
            "\(opcode) type: \(type)"
        case .set_addend_sleb(let addend):
            "\(opcode) addend: \(addend)"
        case let .set_segment_and_offset_uleb(segment, offset):
            "\(opcode) segment: \(segment), offset: \(offset)"
        case .add_addr_uleb(let offset):
            "\(opcode) offset: \(offset)"
        case .do_bind:
            "\(opcode)"
        case .do_bind_add_addr_uleb(let offset):
            "\(opcode) offset: \(offset)"
        case .do_bind_add_addr_imm_scaled(let scale):
            "\(opcode) scale: \(scale)"
        case let .do_bind_uleb_times_skipping_uleb(count, skip):
            "\(opcode) count: \(count), skip: \(skip)"
        case .threaded(let bindSubOpcode):
            "\(opcode) subopecode: \(bindSubOpcode)"
        }
    }
}

public enum BindSubOperation: Sendable {
    case threaded_set_bind_ordinal_table_size_uleb(size: Int)
    case threaded_apply
}

extension BindSubOperation {
    public var opcode: BindSubOpcode {
        switch self {
        case .threaded_set_bind_ordinal_table_size_uleb: .threaded_set_bind_ordinal_table_size_uleb
        case .threaded_apply: .threaded_apply
        }
    }
}

extension BindSubOperation: CustomStringConvertible {
    public var description: String {
        switch self {
        case .threaded_set_bind_ordinal_table_size_uleb(let size):
            "\(opcode) size: \(size)"
        case .threaded_apply:
            "\(opcode)"
        }
    }
}

extension BindOperation {
    internal static func readNext(
        basePointer: UnsafePointer<UInt8>,
        bindSize: Int,
        nextOffset: inout Int
    ) -> BindOperation? {
        guard nextOffset < bindSize else { return nil }

        guard let operation = decode(
            basePointer: basePointer,
            bindSize: bindSize,
            nextOffset: &nextOffset
        ) else {
            // Keep both iterators exhausted after any decoding failure.
            nextOffset = bindSize
            return nil
        }
        return operation
    }
}

extension BindOperation {
    private static func decode(
        basePointer: UnsafePointer<UInt8>,
        bindSize: Int,
        nextOffset: inout Int
    ) -> BindOperation? {
        let val = basePointer.advanced(by: nextOffset).pointee
        nextOffset += MemoryLayout<UInt8>.size

        let imm = Int32(val) & BIND_IMMEDIATE_MASK
        let opcodeRaw = Int32(val) & BIND_OPCODE_MASK
        guard let opcode = BindOpcode(rawValue: opcodeRaw) else {
            return nil
        }

        switch opcode {
        case .done:
            return .done

        case .set_dylib_ordinal_imm:
            return .set_dylib_ordinal_imm(ordinal: Int(imm))

        case .set_dylib_ordinal_uleb:
            guard let value = basePointer.readULEB128(at: &nextOffset, maxOffset: bindSize) else {
                return nil
            }
            return .set_dylib_ordinal_uleb(ordinal: Int(truncatingIfNeeded: value))

        case .set_dylib_special_imm:
            let libraryOrdinal: Int32
            if imm == 0 { libraryOrdinal = 0 } else {
                let signExtended = UInt8(BIND_OPCODE_MASK | imm)
                libraryOrdinal = Int32(Int8(bitPattern: signExtended))
            }

            guard let special = BindSpecial(rawValue: libraryOrdinal) else {
                return nil
            }
            return .set_dylib_special_imm(special: special)

        case .set_symbol_trailing_flags_imm:
            guard let string = basePointer.readString(at: &nextOffset, maxOffset: bindSize) else {
                return nil
            }
            return .set_symbol_trailing_flags_imm(flags: UInt(imm), symbol: string)

        case .set_type_imm:
            let type = BindType(rawValue: imm) ?? .pointer
            return .set_type_imm(type: type)

        case .set_addend_sleb:
            guard let value = basePointer.readSLEB128(at: &nextOffset, maxOffset: bindSize) else {
                return nil
            }
            return .set_addend_sleb(addend: value)

        case .set_segment_and_offset_uleb:
            guard let value = basePointer.readULEB128(at: &nextOffset, maxOffset: bindSize) else {
                return nil
            }
            return .set_segment_and_offset_uleb(segment: UInt(imm), offset: value)

        case .add_addr_uleb:
            guard let value = basePointer.readULEB128(at: &nextOffset, maxOffset: bindSize) else {
                return nil
            }
            return .add_addr_uleb(offset: value)

        case .do_bind:
            return .do_bind

        case .do_bind_add_addr_uleb:
            guard let value = basePointer.readULEB128(at: &nextOffset, maxOffset: bindSize) else {
                return nil
            }
            return .do_bind_add_addr_uleb(offset: value)

        case .do_bind_add_addr_imm_scaled:
            return .do_bind_add_addr_imm_scaled(scale: UInt64(imm))

        case .do_bind_uleb_times_skipping_uleb:
            guard let count = basePointer.readULEB128(at: &nextOffset, maxOffset: bindSize) else {
                return nil
            }

            guard let skip = basePointer.readULEB128(at: &nextOffset, maxOffset: bindSize) else {
                return nil
            }

            return .do_bind_uleb_times_skipping_uleb(count: count, skip: skip)

        case .threaded:
            guard let subopcode = BindSubOpcode(rawValue: imm) else {
                return nil
            }
            switch subopcode {
            case .threaded_apply:
                return .threaded(.threaded_apply)
            case .threaded_set_bind_ordinal_table_size_uleb:
                guard let size = basePointer.readULEB128(at: &nextOffset, maxOffset: bindSize) else {
                    return nil
                }
                return .threaded(.threaded_set_bind_ordinal_table_size_uleb(size: Int(truncatingIfNeeded: size)))
            }
        }
    }
}
