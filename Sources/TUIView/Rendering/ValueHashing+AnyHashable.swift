//  🖥️ TUI — A Terminal UI framework for Swift
//  ValueHashing+AnyHashable.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - AnyHashable

// Measured in PROFILE-ROUND-3 (2026-12-05).
/// Its base, opened: the base's type, then the base by that type's plan — what
/// any existential's payload mixes (``ValueHashPlans/mixOpened(_:into:)``).
///
/// Walked by its fields, as it was, an `AnyHashable` is one existential, of
/// the standard library's own box protocol, which no opener here can name: so
/// it was opened by a cast (``ExistentialField/other(_:)``), which boxes the
/// existential in an `Any` to find its dynamic type and then casts to it, for
/// every `AnyHashable` in every value hashed. A tab view's sidebar holds its
/// tabs' values as `AnyHashable`s, and its rows are hashed at every level of
/// the sidebar's measure: Stress `app-shapes/sidebar-tabs` opened 1.16 million
/// of them in 50 frames (`--census`, a `TUI_VALUE_HASH_CENSUS` build), 38% of
/// its main thread in a Time Profiler trace.
///
/// `base` is the value the box holds, as `Any`, and opening an `Any` reads
/// its type from the container: no box for the existential, and no cast. What
/// it mixes is the base where the cast mixed the box around it (the box's type,
/// then its one field, the base), which tells the same values apart: a box
/// type is one per base type. Not the `AnyHashable`'s `hashValue`, which is
/// the base's own `hash(into:)`: a type may hash fewer fields than it draws,
/// and the value hash keys what a view draws (``ValueHashPlans``).
extension AnyHashable: _ValueHashing {
    package static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        let base = unsafe pointer.assumingMemoryBound(to: Self.self).pointee.base
        func opened<Payload>(_ payload: Payload) -> Bool {
            plans.mixOpened(payload, into: &hash)
        }
        return _openExistential(base, do: opened)
    }
}
