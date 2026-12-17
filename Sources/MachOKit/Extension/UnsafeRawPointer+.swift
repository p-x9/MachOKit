//
//  UnsafeRawPointer+.swift
//  
//
//  Created by p-x9 on 2023/11/28.
//  
//

import Foundation

extension UnsafeRawPointer {
    func autoBoundPointee<Out>() -> Out {
        bindMemory(to: Out.self, capacity: 1).pointee
    }
}

extension UnsafeRawPointer {
    /// Creates the runtime pointer for an unslid virtual memory address.
    ///
    /// - Parameters:
    ///   - address: The unslid virtual memory address.
    ///   - vmaddrSlide: The slide to add. May be negative.
    ///
    /// Returns `nil` if `address` does not fit in `UInt`, if adding the
    /// slide overflows or underflows, or if the slid address is zero.
    init?(unslidAddress address: UInt64, vmaddrSlide: Int) {
        guard let address = UInt(exactly: address) else { return nil }
        let (slid, overflow) = vmaddrSlide >= 0
            ? address.addingReportingOverflow(UInt(vmaddrSlide))
            : address.subtractingReportingOverflow(vmaddrSlide.magnitude)
        guard !overflow else { return nil }
        self.init(bitPattern: slid)
    }
}
