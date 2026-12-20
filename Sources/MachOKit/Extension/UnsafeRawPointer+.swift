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
    /// The slide is added with wrapping arithmetic, as dyld does, because
    /// `vmaddrSlide` is itself a pointer-width difference that wraps
    /// (`intptr_t` in dyld). On a 32-bit host, an image mapped 2 GiB or
    /// more away from its vmaddr has a slide that does not fit in `Int`,
    /// and only wrapping addition gets its addresses right.
    ///
    /// Returns `nil` if `address` does not fit in `UInt` or if the slid
    /// address is zero.
    init?(unslidAddress address: UInt64, vmaddrSlide: Int) {
        guard let address = UInt(exactly: address) else { return nil }
        self.init(bitPattern: address &+ UInt(bitPattern: vmaddrSlide))
    }
}
