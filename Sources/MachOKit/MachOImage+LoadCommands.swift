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

// Filter by raw `cmd` so that other load commands are not decoded.
// `text` and `text64` shadow the generic versions in `LoadCommandsProtocol`.
extension MachOImage.LoadCommands {
    var text: SegmentCommand? {
        infos(.segment, as: SegmentCommand.self)
            .first {
                $0.segname == SEG_TEXT
            }
    }

    var text64: SegmentCommand64? {
        infos(.segment64, as: SegmentCommand64.self)
            .first {
                $0.segname == SEG_TEXT
            }
    }

    var linkedit: SegmentCommand? {
        infos(.segment, as: SegmentCommand.self)
            .first {
                $0.segname == SEG_LINKEDIT
            }
    }

    var linkedit64: SegmentCommand64? {
        infos(.segment64, as: SegmentCommand64.self)
            .first {
                $0.segname == SEG_LINKEDIT
            }
    }

    var dyldChainedFixups: LoadCommandInfo<linkedit_data_command>? {
        infos(.dyldChainedFixups, as: LoadCommandInfo<linkedit_data_command>.self)
            .first { _ in true }
    }
}
