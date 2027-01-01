//
//  RelocationInfo.swift
//  
//
//  Created by p-x9 on 2024/01/10.
//  
//

import Foundation

public struct RelocationInfo: LayoutWrapper, Sendable {
    public typealias Layout = relocation_info

    public var layout: Layout

    /// Creates a wrapper for the given C layout.
    public init(layout: Layout) {
        self.layout = layout
    }
}

extension RelocationInfo {
    public var isRelocatedPCRelative: Bool {
        layout.r_pcrel != 0
    }

    public var length: RelocationLength? {
        .init(rawValue: layout.r_length)
    }

    public var isExternal: Bool {
        layout.r_extern != 0
    }

    /// Tests the raw R_SCATTERED bit, which can also be the sign of r_address.
    @available(*, deprecated, message: "Use Relocation.isScattered(for:) with the Mach-O CPU type.")
    public var isScattered: Bool {
        UInt32(bitPattern: layout.r_address) & R_SCATTERED != 0
    }

    public var symbolIndex: Int? {
        isExternal ? numericCast(layout.r_symbolnum) : nil
    }

    public var sectionOrdinal: Int? {
        isExternal ? nil : numericCast(layout.r_symbolnum)
    }

    public func type(for cpuType: CPUType) -> RelocationType? {
        .init(rawValue: layout.r_type, for: cpuType)
    }
}
