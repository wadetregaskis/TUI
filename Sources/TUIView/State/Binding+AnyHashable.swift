//  🖥️ TUI — A Terminal UI framework for Swift
//  Binding+AnyHashable.swift
//
//  Handing a binding to a concrete `Hashable` value to code that takes one
//  type-erased to `AnyHashable`: a selection or a tag shared by values of
//  several types.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension Binding {
    // Measured 2026-10-18 (SwiftUI traps: an `AnyHashable(Int8(7))` written
    // through a projection of a `Binding<Int>` fails its cast). Deliberate
    // deviations S7.
    /// Makes a binding that reads and writes `base`'s value as an
    /// `AnyHashable`, matching SwiftUI's `Binding(_:)` for `AnyHashable`.
    ///
    /// A read wraps `base`'s value in `AnyHashable`; a write unwraps it and
    /// writes it to `base`, under `base`'s transaction when it has one.
    ///
    /// - Note: **Differs from SwiftUI.** Writing a value whose concrete type
    ///   is not `V` traps in SwiftUI. TUI traps in debug builds, and in release
    ///   builds logs a diagnostic and drops the write, leaving `base`
    ///   unchanged. See <doc:DifferencesFromSwiftUI>.
    ///
    /// - Parameter base: The binding to a `Hashable` value to wrap.
    public init<V: Hashable>(_ base: Binding<V>) where Value == AnyHashable {
        self.init(
            get: { AnyHashable(base.wrappedValue) },
            set: { value in
                guard let unwrapped = value.base as? V else {
                    Self.reportMistypedWrite(value, expected: V.self)
                    return
                }
                base.wrappedValue = unwrapped
            })
    }

    /// The words a write of the wrong type through an `AnyHashable`
    /// projection is reported in.
    ///
    /// - Parameters:
    ///   - value: The value written.
    ///   - expected: The base binding's value type.
    ///   - report: Where the message goes: `SoftTrap`, or a test's own log.
    static func reportMistypedWrite<V>(
        _ value: AnyHashable, expected: V.Type, to report: (String) -> Void = { SoftTrap.report($0) }
    ) {
        report(
            "a \(type(of: value.base)) was written through Binding<AnyHashable>(_:), which projects a "
                + "Binding<\(V.self)>: the write is dropped and the binding keeps its value. Write a "
                + "\(V.self), or bind the selection to the type its tags carry.")
    }
}
