//
//  FixedWidthInteger+.swift
//  MachOKit
//
//  Created by p-x9 on 2024/11/20
//  
//

import Foundation

extension FixedWidthInteger {
    var uleb128Size: Int {
        var value = self
        var result = 0

        repeat {
            value = value >> 7
            result += 1
        } while value != 0

        return result
    }
}

extension UInt64 {
    /// Adds a signed displacement.
    /// - Returns: The sum, or nil if it is negative or does not fit in `UInt64`.
    func adding(signed displacement: Int64) -> UInt64? {
        let (result, overflow) = if displacement < 0 {
            subtractingReportingOverflow(displacement.magnitude)
        } else {
            addingReportingOverflow(displacement.magnitude)
        }
        return overflow ? nil : result
    }
}
