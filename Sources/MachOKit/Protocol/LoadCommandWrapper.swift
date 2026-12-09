//
//  LoadCommandWrapper.swift
//  
//
//  Created by p-x9 on 2023/11/29.
//  
//

import Foundation

public protocol LoadCommandWrapper: LayoutWrapper, Sendable where Layout: LoadCommandLayout {
    var offset: Int { get }

    /// Creates a command wrapper from its C layout.
    /// - Parameter offset: Byte offset from the start of the load-command region,
    ///   immediately after the Mach-O header.
    init(_ layout: Layout, offset: Int)

    mutating func swap()
}

extension LoadCommandWrapper {
    public mutating func swap() {
        Layout.swap(&layout)
    }
}
