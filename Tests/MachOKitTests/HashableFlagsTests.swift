import XCTest
@testable import MachOKit

final class HashableFlagsTests: XCTestCase {
    /// A `Hashable` type can store flags without a hand-written `hash(into:)`.
    private struct Dylib: Hashable {
        let name: String
        let flags: DylibUseFlags
    }

    private func assertHashable<Flags: BitFlags & Hashable>(
        _: Flags.Type,
        file: StaticString = #filePath,
        line: UInt = #line
    ) where Flags.RawValue: FixedWidthInteger {
        let first = Flags(rawValue: 1)
        let second = Flags(rawValue: 2)
        let name = "\(Flags.self)"

        XCTAssertEqual(
            Set([first, second, Flags(rawValue: 1)]).count, 2,
            name, file: file, line: line
        )
        XCTAssertEqual(
            [first: "first", second: "second"][Flags(rawValue: 2)], "second",
            name, file: file, line: line
        )
    }

    func testFlagsAreHashable() {
        assertHashable(CodeSignExecSegmentFlags.self)
        assertHashable(DyldCacheMappingFlags.self)
        assertHashable(DylibUseFlags.self)
        assertHashable(ExportSymbolFlags.self)
        assertHashable(MachHeader.Flags.self)
        assertHashable(ObjCImageInfoFlags.self)
        assertHashable(ObjCOptimizationFlags.self)
        assertHashable(SectionAttributes.self)
        assertHashable(SegmentCommandFlags.self)
        assertHashable(SymbolDescription.self)
        assertHashable(SymbolFlags.self)
        assertHashable(VMProtection.self)
    }

    func testFlagsInHashableType() {
        let weak = Dylib(name: "a", flags: .weak_link)
        let reexport = Dylib(name: "a", flags: .reexport)

        XCTAssertEqual(Set([weak, reexport, weak]), [weak, reexport])
    }
}
