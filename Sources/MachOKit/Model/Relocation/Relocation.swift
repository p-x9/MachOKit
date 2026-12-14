//
//  Relocation.swift
//
//
//  Created by p-x9 on 2024/01/10.
//
//

import Foundation

public struct Relocation: Sendable {
    public enum Info: Sendable {
        case general(RelocationInfo)
        case scattered(ScatteredRelocationInfo)
    }

    // Keep the four-byte alignment of Mach-O relocation tables on 64-bit hosts.
    private let layout: relocation_info

    /// Tests the raw R_SCATTERED bit.
    @available(*, deprecated, message: "Use isScattered(for:) with the Mach-O CPU type.")
    public var isScattered: Bool {
        isScattered(for: .any)
    }

    /// Decodes the record using only R_SCATTERED.
    @available(*, deprecated, message: "Use info(for:) with the Mach-O CPU type.")
    public var info: Info {
        info(for: .any)
    }

    /// Returns whether the record uses the scattered relocation format for this CPU.
    public func isScattered(for cpuType: CPUType) -> Bool {
        switch cpuType {
        case .x86_64, .arm64, .arm64_32:
            // These architectures do not use scattered relocations.
            // https://github.com/apple-oss-distributions/cctools/blob/e0d56624eca2a76c2ace4c21850df9e666de4ca5/include/mach-o/x86_64/reloc.h#L28-L29
            // https://github.com/apple-oss-distributions/cctools/blob/e0d56624eca2a76c2ace4c21850df9e666de4ca5/include/mach-o/arm64/reloc.h#L28-L69
            return false
        default:
            return UInt32(bitPattern: layout.r_address) & R_SCATTERED != 0
        }
    }

    /// Decodes the record for the Mach-O CPU type.
    public func info(for cpuType: CPUType) -> Info {
        if isScattered(for: cpuType) {
            return .scattered(.init(layout: autoBitCast(layout)))
        }
        return .general(.init(layout: layout))
    }
}

extension Relocation {
    /// Creates a relocation from its raw record bits.
    public init(rawValue: UInt64) {
        self.layout = autoBitCast(rawValue)
    }
}
