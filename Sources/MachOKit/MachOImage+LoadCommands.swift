//
//  MachOImage+LoadCommands.swift
//
//
//  Created by p-x9 on 2023/11/28.
//  
//

import Foundation

extension MachOImage {
    public struct LoadCommands: Sequence {
        public let start: UnsafeRawPointer
        public let numberOfCommands: Int

        public func makeIterator() -> Iterator {
            Iterator(
                start: start,
                numberOfCommands: numberOfCommands
            )
        }
    }
}

extension MachOImage.LoadCommands {
    public struct Iterator: IteratorProtocol {
        public typealias Element = LoadCommand

        public let start: UnsafeRawPointer
        public let numberOfCommands: Int

        private var nextOffset: Int = 0
        private var nextIndex: Int = 0

        public init(
            start: UnsafeRawPointer,
            numberOfCommands: Int
        ) {
            self.start = start
            self.numberOfCommands = numberOfCommands
        }

        public mutating func next() -> Element? {
            guard nextIndex < numberOfCommands else {
                return nil
            }
            let ptr = start.advanced(by: nextOffset)
                .assumingMemoryBound(to: load_command.self)

            defer {
                nextOffset += numericCast(ptr.pointee.cmdsize)
                nextIndex += 1
            }

            return LoadCommand.convert(ptr, offset: nextOffset)
        }
    }
}

extension MachOImage.LoadCommands: LoadCommandsProtocol {}

extension MachOImage.LoadCommands {
    /// Filters by raw `cmd` so that other load commands are not decoded.
    public func _firstInfo<T: LoadCommandWrapper>(
        _ type: LoadCommandType,
        as _: T.Type,
        where predicate: (T) -> Bool
    ) -> T? {
        for info in infos(type, as: T.self) where predicate(info) {
            return info
        }
        return nil
    }
}
