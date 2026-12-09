//
//  LoadCommands+FilteredInfos.swift
//
//
//  Created by p-x9 on 2026/12/09.
//
//

import Foundation

/// Walks raw load command headers and stops at commands whose `cmd` matches.
///
/// Like the decoding iterators, stops at the first command whose type is unknown.
struct _LoadCommandCursor {
    private var offset = 0
    private var index = 0
    private var finished = false

    mutating func next(
        matching commandTypeRaw: UInt32,
        in base: UnsafeRawPointer,
        size: Int,
        numberOfCommands: Int,
        isSwapped: Bool
    ) -> (pointer: UnsafePointer<load_command>, offset: Int)? {
        while !finished, offset < size, index < numberOfCommands {
            let pointer = base.advanced(by: offset).assumingMemoryBound(to: load_command.self)
            let header = pointer.pointee
            guard LoadCommandType(rawValue: header.cmd) ??
                    LoadCommandType(rawValue: header.cmd.byteSwapped) != nil else {
                finished = true
                return nil
            }
            let current = offset
            offset += Int(isSwapped ? header.cmdsize.byteSwapped : header.cmdsize)
            index += 1
            if (isSwapped ? header.cmd.byteSwapped : header.cmd) == commandTypeRaw {
                return (pointer, current)
            }
        }
        return nil
    }
}

/// Reads the command at `pointer` as `T` without decoding it as ``LoadCommand``.
///
/// Byte-swapped commands still go through ``LoadCommand/swapped()``.
/// `LoadCommandInfo<Layout>` conforms with `Layout` generic, so its
/// `swap()` witness is the unimplemented default, not the layout-specific
/// one. Called from generic code, `swap()` would trap.
@inline(__always)
private func _uncheckedInfo<T: LoadCommandWrapper>(
    _ pointer: UnsafePointer<load_command>,
    offset: Int,
    isSwapped: Bool
) -> T? {
    if isSwapped {
        return LoadCommand.convert(pointer, offset: offset)?.swapped().info as? T
    }
    assert(
        LoadCommand.convert(pointer, offset: offset)?.info is T,
        "\(T.self) is not the payload type of load command \(pointer.pointee.cmd)"
    )
    return T(UnsafeRawPointer(pointer).autoBoundPointee(), offset: offset)
}

extension MachOFile.LoadCommands {
    /// Load commands of `type`, decoded as `T`, in order.
    ///
    /// Unlike ``LoadCommandsProtocol/infos(of:)``, reads only each command's
    /// `cmd` and `cmdsize`, and decodes only the matching commands.
    ///
    /// - Important: `T` must be the payload type of `type`
    ///   (for example `.segment64` and ``SegmentCommand64``).
    ///   Otherwise the sequence is empty.
    @_spi(Support)
    public func infos<T: LoadCommandWrapper>(
        _ type: LoadCommandType,
        as _: T.Type
    ) -> some Sequence<T> {
        let (data, numberOfCommands, isSwapped) = (data, numberOfCommands, isSwapped)
        let commandTypeRaw = type.rawValue
        return sequence(state: _LoadCommandCursor()) { cursor -> T? in
            data.withUnsafeBytes { buffer -> T? in
                guard let base = buffer.baseAddress else { return nil }
                while let (pointer, offset) = cursor.next(
                    matching: commandTypeRaw, in: base, size: buffer.count,
                    numberOfCommands: numberOfCommands, isSwapped: isSwapped
                ) {
                    guard var command = LoadCommand.convert(pointer, offset: offset) else { continue }
                    if isSwapped { command = command.swapped() }
                    if let info = command.info as? T { return info }
                }
                return nil
            }
        }
    }
}

extension MachOImage.LoadCommands {
    /// Load commands of `type`, decoded as `T`, in order.
    ///
    /// Unlike ``LoadCommandsProtocol/infos(of:)``, reads only each command's
    /// `cmd` and `cmdsize`, and decodes only the matching commands.
    ///
    /// - Important: `T` must be the payload type of `type`
    ///   (for example `.segment64` and ``SegmentCommand64``).
    ///   Otherwise the sequence is empty.
    @_spi(Support)
    public func infos<T: LoadCommandWrapper>(
        _ type: LoadCommandType,
        as _: T.Type
    ) -> some Sequence<T> {
        let (start, numberOfCommands) = (start, numberOfCommands)
        let commandTypeRaw = type.rawValue
        return sequence(state: _LoadCommandCursor()) { cursor -> T? in
            while let (pointer, offset) = cursor.next(
                matching: commandTypeRaw, in: start, size: .max,
                numberOfCommands: numberOfCommands, isSwapped: false
            ) {
                guard let command = LoadCommand.convert(pointer, offset: offset) else { continue }
                if let info = command.info as? T { return info }
            }
            return nil
        }
    }
}

extension MachOFile.LoadCommands {
    /// Load commands of `type` as `T`, in order, without decoding them as
    /// ``LoadCommand``.
    ///
    /// - Important: `T` must be the payload type of `type`. This is checked
    ///   only by an assertion in debug builds.
    func _uncheckedInfos<T: LoadCommandWrapper>(
        _ type: LoadCommandType,
        as _: T.Type
    ) -> some Sequence<T> {
        let (data, numberOfCommands, isSwapped) = (data, numberOfCommands, isSwapped)
        let commandTypeRaw = type.rawValue
        return sequence(state: _LoadCommandCursor()) { cursor -> T? in
            data.withUnsafeBytes { buffer -> T? in
                guard let base = buffer.baseAddress,
                      let (pointer, offset) = cursor.next(
                        matching: commandTypeRaw, in: base, size: buffer.count,
                        numberOfCommands: numberOfCommands, isSwapped: isSwapped
                      ) else {
                    return nil
                }
                // Commands of one type share a layout size and come in order,
                // so once one does not fit, none of the rest do.
                guard MemoryLayout<T.Layout>.size <= buffer.count - offset else {
                    return nil
                }
                return _uncheckedInfo(pointer, offset: offset, isSwapped: isSwapped)
            }
        }
    }
}

extension MachOImage.LoadCommands {
    /// Load commands of `type` as `T`, in order, without decoding them as
    /// ``LoadCommand``.
    ///
    /// - Important: `T` must be the payload type of `type`. This is checked
    ///   only by an assertion in debug builds.
    func _uncheckedInfos<T: LoadCommandWrapper>(
        _ type: LoadCommandType,
        as _: T.Type
    ) -> some Sequence<T> {
        let (start, numberOfCommands) = (start, numberOfCommands)
        let commandTypeRaw = type.rawValue
        return sequence(state: _LoadCommandCursor()) { cursor -> T? in
            guard let (pointer, offset) = cursor.next(
                matching: commandTypeRaw, in: start, size: .max,
                numberOfCommands: numberOfCommands, isSwapped: false
            ) else {
                return nil
            }
            return _uncheckedInfo(pointer, offset: offset, isSwapped: false)
        }
    }
}
