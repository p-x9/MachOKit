//
//  LoadCommandsProtocol.swift
//
//
//  Created by p-x9 on 2023/12/04.
//  
//

import Foundation

public protocol LoadCommandsProtocol: Sequence<LoadCommand> {
    /// Returns the first load command of `type` that satisfies `predicate`,
    /// decoded as `T`.
    ///
    /// `T` must be the payload type of `type`
    /// (for example `.segment64` and ``SegmentCommand64``).
    /// Otherwise the result is `nil`.
    ///
    /// The default implementation decodes every load command in order.
    /// Conforming types can provide a faster lookup.
    func _firstInfo<T: LoadCommandWrapper>(
        _ type: LoadCommandType,
        as: T.Type,
        where predicate: (T) -> Bool
    ) -> T?
}

extension LoadCommandsProtocol {
    public func _firstInfo<T: LoadCommandWrapper>(
        _ type: LoadCommandType,
        as: T.Type,
        where predicate: (T) -> Bool
    ) -> T? {
        for command in self where command.type == type {
            guard let info = command.info as? T else { continue }
            if predicate(info) { return info }
        }
        return nil
    }

    func _firstInfo<T: LoadCommandWrapper>(
        _ type: LoadCommandType,
        as: T.Type
    ) -> T? {
        _firstInfo(type, as: T.self, where: { _ in true })
    }
}

extension LoadCommandsProtocol {
    public func of(_ type: LoadCommandType) -> AnySequence<LoadCommand> {
        AnySequence(
            lazy.filter {
                $0.type == type
            }
        )
    }

    public func infos<T>(
        of type: @escaping (T) -> LoadCommand
    ) -> AnySequence<T> {
        AnySequence(
            lazy.compactMap { cmd in
                guard let info = cmd.info as? T else { return nil }
                guard type(info).type == cmd.type else { return nil }
                return info
            }
        )
    }

    public func info<T>(
        of type: @escaping (T) -> LoadCommand
    ) -> T? {
        infos(of: type)
            .first(where: { _ in true })
    }
}

extension LoadCommandsProtocol {
    var text: SegmentCommand? {
        _firstInfo(.segment, as: SegmentCommand.self) {
            $0.segname == SEG_TEXT
        }
    }

    var text64: SegmentCommand64? {
        _firstInfo(.segment64, as: SegmentCommand64.self) {
            $0.segname == SEG_TEXT
        }
    }

    var linkedit: SegmentCommand? {
        _firstInfo(.segment, as: SegmentCommand.self) {
            $0.segname == SEG_LINKEDIT
        }
    }

    var linkedit64: SegmentCommand64? {
        _firstInfo(.segment64, as: SegmentCommand64.self) {
            $0.segname == SEG_LINKEDIT
        }
    }

    var symtab: LoadCommandInfo<symtab_command>? {
        _firstInfo(.symtab, as: LoadCommandInfo<symtab_command>.self)
    }

    var dysymtab: LoadCommandInfo<dysymtab_command>? {
        _firstInfo(.dysymtab, as: LoadCommandInfo<dysymtab_command>.self)
    }

    var functionStarts: LoadCommandInfo<linkedit_data_command>? {
        _firstInfo(.functionStarts, as: LoadCommandInfo<linkedit_data_command>.self)
    }

    var dataInCode: LoadCommandInfo<linkedit_data_command>? {
        _firstInfo(.dataInCode, as: LoadCommandInfo<linkedit_data_command>.self)
    }

    var dyldChainedFixups: LoadCommandInfo<linkedit_data_command>? {
        _firstInfo(.dyldChainedFixups, as: LoadCommandInfo<linkedit_data_command>.self)
    }

    var idDylib: DylibCommand? {
        _firstInfo(.idDylib, as: DylibCommand.self)
    }

    var encryptionInfo: EncryptionInfoCommand? {
        _firstInfo(.encryptionInfo, as: EncryptionInfoCommand.self)
    }

    var encryptionInfo64: EncryptionInfoCommand64? {
        _firstInfo(.encryptionInfo64, as: EncryptionInfoCommand64.self)
    }

    var codeSignature: LoadCommandInfo<linkedit_data_command>? {
        _firstInfo(.codeSignature, as: LoadCommandInfo<linkedit_data_command>.self)
    }

    var buildVersion: BuildVersionCommand? {
        _firstInfo(.buildVersion, as: BuildVersionCommand.self)
    }

    func versionMin(_ type: LoadCommandType) -> VersionMinCommand? {
        _firstInfo(type, as: VersionMinCommand.self)
    }

    var lazyLoadDylibInfos: AnySequence<LoadCommandInfo<linkedit_data_command>> {
        infos(of: LoadCommand.lazyLoadDylibInfo)
    }
}
