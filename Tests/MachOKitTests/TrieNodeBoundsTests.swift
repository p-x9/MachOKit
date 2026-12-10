//
//  TrieNodeBoundsTests.swift
//  MachOKit
//

import XCTest
@_spi(Support) @testable import MachOKit

final class TrieNodeBoundsTests: XCTestCase {
    // offset 0:  root, children: "_" -> 4
    // offset 4:  "_", children: "a" -> 11, "b" -> 15
    // offset 11: "_a", regular export at 0x10
    // offset 15: "_b", reexport from ordinal 1 as "_c"
    // offset 21: (unreferenced) stub and resolver
    private let trie: [UInt8] = [
        0x00, 0x01, 0x5F, 0x00, 0x04,
        0x00, 0x02, 0x61, 0x00, 0x0B, 0x62, 0x00, 0x0F,
        0x02, 0x00, 0x10, 0x00,
        0x05, 0x08, 0x01, 0x5F, 0x63, 0x00, 0x00,
        0x03, 0x10, 0x20, 0x30, 0x00
    ]

    private func read(
        _ bytes: [UInt8],
        trieSize: Int? = nil,
        offset: Int = 0
    ) -> (entry: ExportTrieEntry?, nextOffset: Int) {
        var nextOffset = offset
        let entry: ExportTrieEntry? = bytes.withUnsafeBufferPointer {
            .readNext(
                basePointer: $0.baseAddress!,
                trieSize: trieSize ?? bytes.count,
                nextOffset: &nextOffset
            )
        }
        return (entry, nextOffset)
    }
}

// MARK: - valid
extension TrieNodeBoundsTests {
    func testReadNextDecodesValidNodes() throws {
        var (entry, nextOffset) = read(trie)
        var node = try XCTUnwrap(entry)
        XCTAssertEqual(node.offset, 0)
        XCTAssertEqual(node.terminalSize, 0)
        XCTAssertNil(node.content)
        XCTAssertEqual(node.children.map(\.label), ["_"])
        XCTAssertEqual(node.children.map(\.offset), [4])
        XCTAssertEqual(nextOffset, 5)

        (entry, nextOffset) = read(trie, offset: 5)
        node = try XCTUnwrap(entry)
        XCTAssertEqual(node.offset, 5)
        XCTAssertFalse(node.isTerminal)
        XCTAssertEqual(node.children.map(\.label), ["a", "b"])
        XCTAssertEqual(node.children.map(\.offset), [11, 15])
        XCTAssertEqual(nextOffset, 13)

        (entry, nextOffset) = read(trie, offset: 13)
        node = try XCTUnwrap(entry)
        XCTAssertEqual(node.terminalSize, 2)
        XCTAssertEqual(node.content?.flags?.rawValue, 0)
        XCTAssertEqual(node.content?.symbolOffset, 0x10)
        XCTAssertTrue(node.children.isEmpty)
        XCTAssertEqual(nextOffset, 17)

        (entry, nextOffset) = read(trie, offset: 17)
        node = try XCTUnwrap(entry)
        XCTAssertEqual(node.terminalSize, 5)
        XCTAssertEqual(node.content?.flags, .reexport)
        XCTAssertEqual(node.content?.ordinal, 1)
        XCTAssertEqual(node.content?.importedName, "_c")
        XCTAssertNil(node.content?.symbolOffset)
        XCTAssertEqual(nextOffset, 24)

        (entry, nextOffset) = read(trie, offset: 24)
        node = try XCTUnwrap(entry)
        XCTAssertEqual(node.terminalSize, 3)
        XCTAssertEqual(node.content?.flags, .stub_and_resolver)
        XCTAssertEqual(node.content?.stub, 0x20)
        XCTAssertEqual(node.content?.resolver, 0x30)
        XCTAssertEqual(nextOffset, trie.count)

        XCTAssertNil(read(trie, offset: trie.count).entry)
        XCTAssertNil(read(trie, offset: -1).entry)
    }
}

// MARK: - malformed
extension TrieNodeBoundsTests {
    func testReadNextRejectsTruncatedTerminalSize() {
        XCTAssertNil(read([0x80]).entry)
        XCTAssertNil(read([0x80, 0x80]).entry)
        // terminated only outside of the trie
        XCTAssertNil(read([0x80, 0x00, 0x00], trieSize: 1).entry)
    }

    func testReadNextRejectsOverflowingTerminalSize() {
        // fits in 64 bits, but not in the trie (and not in `Int`)
        XCTAssertNil(read([UInt8](repeating: 0xFF, count: 9) + [0x01, 0x00]).entry)
    }

    func testReadNextRejectsTruncatedTerminal() {
        // terminal payload is longer than the trie
        XCTAssertNil(read([0x05, 0x00]).entry)
        XCTAssertNil(read([0x02, 0x00, 0x10, 0x00], trieSize: 2).entry)
        // ULEB128 in the payload is not terminated inside the trie
        XCTAssertNil(read([0x02, 0x00, 0x80]).entry)
        // flags do not fit in `ExportSymbolFlags.RawValue`
        XCTAssertNil(read([0x06, 0x80, 0x80, 0x80, 0x80, 0x08, 0x00, 0x00]).entry)
    }

    func testReadNextRejectsTerminalContentBeyondTerminalSize() {
        // reexport name is not terminated inside the terminal payload
        XCTAssertNil(read([0x03, 0x08, 0x00, 0x61, 0x00]).entry)
        // reexport name is not terminated inside the trie
        XCTAssertNil(read([0x03, 0x08, 0x00, 0x61]).entry)
        // resolver offset lies behind the terminal payload
        XCTAssertNil(read([0x02, 0x10, 0x01, 0x00]).entry)
    }

    func testReadNextRejectsChildLabelWithoutTerminator() {
        XCTAssertNil(read([0x00, 0x01, 0x61]).entry)
        XCTAssertNil(read([0x00, 0x01]).entry)
        // terminator exists, but outside of the trie
        XCTAssertNil(read([0x00, 0x01, 0x61, 0x00, 0x00], trieSize: 3).entry)
    }

    func testReadNextRejectsMalformedChildOffset() {
        // truncated
        XCTAssertNil(read([0x00, 0x01, 0x61, 0x00]).entry)
        XCTAssertNil(read([0x00, 0x01, 0x61, 0x00, 0x80]).entry)
        // beyond the trie
        XCTAssertNil(read([0x00, 0x01, 0x61, 0x00, 0x05]).entry)
        XCTAssertNil(read([0x00, 0x01, 0x61, 0x00, 0xFF, 0x7F]).entry)
        // last valid offset
        XCTAssertNotNil(read([0x00, 0x01, 0x61, 0x00, 0x04]).entry)
    }

    func testTrieTreeStopsAtMalformedNode() {
        let bytes: [UInt8] = [0x00, 0x01, 0x61, 0x00, 0x05, 0x00, 0x01, 0x62]
        let tree = DataTrieTree<ExportTrieNodeContent>(data: Data(bytes))
        XCTAssertEqual(Array(tree).map(\.offset), [0])
        XCTAssertEqual(tree.entries.map(\.offset), [0])
        XCTAssertNil(tree.element(atOffset: 5))
        XCTAssertNil(tree._search(by: "ab"))
    }

    func testTrieTreeStopsAtCycle() {
        // child "a" points back to the root
        let tree = DataTrieTree<ExportTrieNodeContent>(data: Data([0x00, 0x01, 0x61, 0x00, 0x00]))
        XCTAssertEqual(tree.entries.map(\.offset), [0])
        XCTAssertTrue(tree.exportedSymbols.isEmpty)
        XCTAssertNil(tree._search(by: "aa"))

        // empty label pointing back to the root
        let emptyLabel = DataTrieTree<ExportTrieNodeContent>(data: Data([0x00, 0x01, 0x00, 0x00]))
        XCTAssertNil(emptyLabel._search(by: "a"))
        XCTAssertTrue(emptyLabel._search(byKeyPrefix: "a").isEmpty)
    }
}

// MARK: - traversal
extension TrieNodeBoundsTests {
    func testTrieTreeVisitsSharedNodeViaEveryParent() {
        // offset 0: root, children: "a" -> 8, "b" -> 8
        // offset 8: regular export at 0x10
        let bytes: [UInt8] = [
            0x00, 0x02, 0x61, 0x00, 0x08, 0x62, 0x00, 0x08,
            0x02, 0x00, 0x10, 0x00
        ]
        let tree = DataTrieTree<ExportTrieNodeContent>(data: Data(bytes))
        XCTAssertEqual(tree.entries.map(\.offset), [0, 8, 8])
        XCTAssertEqual(tree.exportedSymbols.map(\.name), ["a", "b"])
        XCTAssertEqual(tree.exportedSymbols.map(\.offset), [0x10, 0x10])
    }

    func testTrieTreeStopsAtCycleBelowRoot() {
        // offset 0: root, children: "a" -> 5
        // offset 5: "a", terminal 0x10, children: "b" -> 0 (root), "c" -> 5 (self)
        let bytes: [UInt8] = [
            0x00, 0x01, 0x61, 0x00, 0x05,
            0x02, 0x00, 0x10, 0x02, 0x62, 0x00, 0x00, 0x63, 0x00, 0x05
        ]
        let tree = DataTrieTree<ExportTrieNodeContent>(data: Data(bytes))
        XCTAssertEqual(tree.entries.map(\.offset), [0, 5])
        XCTAssertEqual(tree.exportedSymbols.map(\.name), ["a"])
    }

    func testTrieTreeVisitsNodeBehindItsParent() {
        // offset 0: root, children: "a" -> 9
        // offset 5: "ab", regular export at 0x10
        // offset 9: "a", children: "b" -> 5 (lower offset, but not a cycle)
        let bytes: [UInt8] = [
            0x00, 0x01, 0x61, 0x00, 0x09,
            0x02, 0x00, 0x10, 0x00,
            0x00, 0x01, 0x62, 0x00, 0x05
        ]
        let tree = DataTrieTree<ExportTrieNodeContent>(data: Data(bytes))
        XCTAssertEqual(tree.entries.map(\.offset), [0, 9, 5])
        XCTAssertEqual(tree.exportedSymbols.map(\.name), ["ab"])
        XCTAssertEqual(tree._search(by: "ab")?.offset, 5)
    }

    func testTrieTreeStopsAtCycleClosedByHigherOffset() {
        // offset 0:  root, children: "a" -> 10
        // offset 5:  "ab", children: "c" -> 10 (back to its parent)
        // offset 10: "a", children: "b" -> 5
        let bytes: [UInt8] = [
            0x00, 0x01, 0x61, 0x00, 0x0A,
            0x00, 0x01, 0x63, 0x00, 0x0A,
            0x00, 0x01, 0x62, 0x00, 0x05
        ]
        let tree = DataTrieTree<ExportTrieNodeContent>(data: Data(bytes))
        XCTAssertEqual(tree.entries.map(\.offset), [0, 10, 5])
        XCTAssertTrue(tree.exportedSymbols.isEmpty)
    }

    func testTrieTreeStopsAtCycleInDeepPath() {
        // Chain of nodes with a single child "a", node `i` at offset `8 * i`.
        // The last node points back into the chain and to the root, deeper
        // than the walk's linear path search.
        let depth = 100
        func uleb4(_ value: UInt32) -> [UInt8] {
            [
                UInt8(value & 0x7F) | 0x80,
                UInt8((value >> 7) & 0x7F) | 0x80,
                UInt8((value >> 14) & 0x7F) | 0x80,
                UInt8((value >> 21) & 0x7F)
            ]
        }
        var bytes: [UInt8] = []
        for i in 0..<depth {
            bytes += [0x00, 0x01, 0x61, 0x00] + uleb4(UInt32(8 * (i + 1)))
        }
        // last node: "z" -> node 40, "y" -> root, "x" -> terminal after it
        let terminalOffset = UInt32(8 * depth + 20)
        bytes += [0x00, 0x03]
        bytes += [0x7A, 0x00] + uleb4(8 * 40)
        bytes += [0x79, 0x00] + uleb4(0)
        bytes += [0x78, 0x00] + uleb4(terminalOffset)
        XCTAssertEqual(bytes.count, Int(terminalOffset))
        bytes += [0x02, 0x00, 0x10, 0x00]

        let tree = DataTrieTree<ExportTrieNodeContent>(data: Data(bytes))
        XCTAssertEqual(
            tree.entries.map(\.offset),
            (0...depth).map { 8 * $0 } + [Int(terminalOffset)]
        )
        XCTAssertEqual(
            tree.exportedSymbols.map(\.name),
            [String(repeating: "a", count: depth) + "x"]
        )
    }

    func testTrieTreeHandlesDeepChain() {
        // Each node has a single child "a" with a 4-byte padded ULEB128 offset,
        // so node `i` lives at offset `8 * i`. The last node is a terminal.
        let depth = 200_000
        var bytes: [UInt8] = []
        bytes.reserveCapacity(depth * 8 + 4)
        for i in 0..<depth {
            let next = UInt32(8 * (i + 1))
            bytes += [0x00, 0x01, 0x61, 0x00]
            bytes += [
                UInt8(next & 0x7F) | 0x80,
                UInt8((next >> 7) & 0x7F) | 0x80,
                UInt8((next >> 14) & 0x7F) | 0x80,
                UInt8((next >> 21) & 0x7F)
            ]
        }
        bytes += [0x02, 0x00, 0x10, 0x00]

        let tree = DataTrieTree<ExportTrieNodeContent>(data: Data(bytes))
        XCTAssertEqual(tree.entries.count, depth + 1)
        let symbols = tree.exportedSymbols
        XCTAssertEqual(symbols.count, 1)
        XCTAssertEqual(symbols.first?.name, String(repeating: "a", count: depth))
        XCTAssertEqual(symbols.first?.offset, 0x10)
    }
}

// MARK: - traversal against a reference walk
extension TrieNodeBoundsTests {
    /// Compares the trie walk with a plain recursive walk that skips a child
    /// only when its node is already on the path, over random tries with
    /// cycles, shared nodes, nodes laid out in any order and paths deeper
    /// than the walk's linear path search.
    func testTrieTreeWalkMatchesReference() {
        var rng = SplitMix64(seed: 0x4D61_6368_4F4B_6974)
        for iteration in 0..<3_000 {
            let bytes = randomTrie(using: &rng)
            let tree = DataTrieTree<ExportTrieNodeContent>(data: Data(bytes))
            guard let root = tree.element(atOffset: 0) else { continue }

            var expected: [(offset: Int, name: String)] = []
            var path: [Int] = []
            func walk(_ entry: TrieNode<ExportTrieNodeContent>, name: String) {
                expected.append((entry.offset, name))
                path.append(entry.offset)
                for child in entry.children {
                    guard let next = tree.element(atOffset: Int(child.offset)),
                          !path.contains(next.offset) else {
                        continue
                    }
                    walk(next, name: name + child.label)
                }
                path.removeLast()
            }
            walk(root, name: "")

            XCTAssertEqual(
                tree.entries.map(\.offset),
                expected.map(\.offset),
                "iteration \(iteration): \(bytes)"
            )
            XCTAssertEqual(
                tree.exportedSymbols.map(\.name),
                expected
                    .filter { tree.element(atOffset: $0.offset)?.content != nil }
                    .map(\.name),
                "iteration \(iteration): \(bytes)"
            )
        }
    }

    /// Random trie of a chain of up to 80 nodes with extra nodes and edges
    /// between any nodes, laid out in a random order with the root at offset 0.
    private func randomTrie(using rng: inout SplitMix64) -> [UInt8] {
        let chain = Int.random(in: 0...80, using: &rng)
        let count = chain + Int.random(in: 1...20, using: &rng)
        var edges: [[(label: UInt8, target: Int)]] = Array(repeating: [], count: count)
        for node in 1..<max(count, 1) {
            let parent = node <= chain ? node - 1 : Int.random(in: 0..<node, using: &rng)
            edges[parent].append((UInt8.random(in: 0x61...0x64, using: &rng), node))
        }
        for _ in 0..<Int.random(in: 0...6, using: &rng) {
            let source = Int.random(in: 0..<count, using: &rng)
            let edge = (label: UInt8.random(in: 0x61...0x64, using: &rng), target: Int.random(in: 0..<count, using: &rng))
            edges[source].insert(edge, at: Int.random(in: 0...edges[source].count, using: &rng))
        }
        let isTerminal = (0..<count).map { _ in Bool.random(using: &rng) }

        var order = Array(1..<count)
        switch Int.random(in: 0..<3, using: &rng) {
        case 0: order.shuffle(using: &rng)
        case 1: order.reverse()
        default: break
        }
        order.insert(0, at: 0)

        // terminal: size 2, flags 0, address 0x10; child offsets as 4-byte ULEB128
        func size(_ node: Int) -> Int {
            (isTerminal[node] ? 3 : 1) + 1 + edges[node].count * 6
        }
        var offsets = Array(repeating: 0, count: count)
        var next = 0
        for node in order {
            offsets[node] = next
            next += size(node)
        }
        var bytes: [UInt8] = []
        for node in order {
            bytes += isTerminal[node] ? [0x02, 0x00, 0x10] : [0x00]
            bytes.append(UInt8(edges[node].count))
            for edge in edges[node] {
                let offset = UInt32(offsets[edge.target])
                bytes += [edge.label, 0x00]
                bytes += [
                    UInt8(offset & 0x7F) | 0x80,
                    UInt8((offset >> 7) & 0x7F) | 0x80,
                    UInt8((offset >> 14) & 0x7F) | 0x80,
                    UInt8((offset >> 21) & 0x7F)
                ]
            }
        }
        return bytes
    }
}

/// Deterministic generator so that failures reproduce
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_133E_8EB5
        return z ^ (z >> 31)
    }
}
