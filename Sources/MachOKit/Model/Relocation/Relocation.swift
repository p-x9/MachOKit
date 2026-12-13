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

    public let _data: UInt64

    public var isScattered: Bool {
        _data & UInt64(R_SCATTERED) != 0
    }

    public var info: Info {
        var buffer = _data
        if isScattered {
            let info: ScatteredRelocationInfo = withUnsafePointer(
                to: &buffer, {
                    let ptr = UnsafeRawPointer($0)
                    return ptr.autoBoundPointee()
                }
            )
            return .scattered(info)
        } else {
            return .general(generalInfo)
        }
    }
}

extension Relocation {
    // In 64-bit kernel filesets the high bit can be the sign of r_address.
    internal var generalInfo: RelocationInfo {
        withUnsafeBytes(of: _data) { $0.load(as: RelocationInfo.self) }
    }
}

extension Relocation {
    /// Creates a relocation from its raw record bits.
    public init(rawValue: UInt64) {
        self._data = rawValue
    }
}
