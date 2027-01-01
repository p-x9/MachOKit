//
//  TrieNode.swift
//
//
//  Created by p-x9 on 2024/07/05
//
//

import Foundation

@dynamicMemberLookup
public struct TrieNode<Content: TrieNodeContent> {
    public struct Child: Sendable {
        public let label: String
        public let offset: UInt

        /// Creates a child reference. The offset is relative to the start of the trie.
        public init(label: String, offset: UInt) {
            self.label = label
            self.offset = offset
        }
    }

    public let offset: Int
    public let terminalSize: UInt

    // Content
    public var content: Content?

    public var children: [Child]

    @_spi(Support)
    public init(
        offset: Int,
        terminalSize: UInt,
        content: Content?,
        children: [Child]
    ) {
        self.offset = offset
        self.terminalSize = terminalSize
        self.content = content
        self.children = children
    }
}

extension TrieNode {
    public var isTerminal: Bool {
        terminalSize != 0
    }
}

extension TrieNode {
    public static func readNext(
        basePointer: UnsafePointer<UInt8>,
        trieSize: Int,
        nextOffset: inout Int
    ) -> Self? {
        guard nextOffset >= 0, nextOffset < trieSize else { return nil }

        let offset = nextOffset
        guard let terminalSize = basePointer.readULEB128(at: &nextOffset, maxOffset: trieSize),
              terminalSize <= UInt64(trieSize - nextOffset) else {
            return nil
        }

        var entry = TrieNode(
            offset: offset,
            terminalSize: UInt(terminalSize),
            content: nil,
            children: []
        )

        var childrenOffset = nextOffset + Int(terminalSize)

        if terminalSize != 0 {
            guard let content = Content.read(
                basePointer: basePointer,
                maxOffset: childrenOffset,
                nextOffset: &nextOffset
            ) else {
                return nil
            }
            entry.content = content
        }

        guard childrenOffset < trieSize else { return entry }

        let numberOfChildren = basePointer
            .advanced(by: childrenOffset)
            .pointee
        childrenOffset += MemoryLayout<UInt8>.size

        for _ in 0..<numberOfChildren {
            guard let string = basePointer.readString(at: &childrenOffset, maxOffset: trieSize),
                  let value = basePointer.readULEB128(at: &childrenOffset, maxOffset: trieSize),
                  value < UInt64(trieSize) else {
                return nil
            }

            let child = TrieNode.Child(label: string, offset: UInt(value))
            entry.children.append(child)
        }

        nextOffset = childrenOffset

        return entry
    }
}

extension TrieNode {
    public subscript<Value>(dynamicMember keyPath: KeyPath<Content, Value?>) -> Value? {
        content?[keyPath: keyPath]
    }

    public subscript<Value>(dynamicMember keyPath: KeyPath<Content, Value>) -> Value? {
        content?[keyPath: keyPath]
    }
}

extension TrieNode: Sendable where Content: Sendable {}
