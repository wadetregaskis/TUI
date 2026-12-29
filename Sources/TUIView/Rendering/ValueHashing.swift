//  🖥️ TUI — A Terminal UI framework for Swift
//  ValueHashing.swift
//
//  How the value hash reads the values whose bytes it must not read whole:
//  the typed opt-in a type can make, the optional's case, and an
//  existential's payload — all through typed Swift, never by reading how
//  Swift lays out an enum's case or an existential's container.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIStyling

// MARK: - The opt-ins

/// A type whose value hash is mixed by typed Swift that reads it, rather than
/// from its bytes: `Optional` (its case, then its payload), `ConditionalView`
/// (its branch, then the branch's content), and a handful of TUI's own
/// payload enums (their case, then its payload). An existential field needs
/// none: the plan opens it (`ExistentialField`) — `AnyView`'s content so.
///
/// For a type some of whose bytes can be left undefined by a value that is
/// perfectly well formed — an enum's inactive payload, the half of a `nil` its
/// spare values do not spell, an existential's unused buffer words — so no
/// fixed choice of bytes is safe to read, but a `switch`, a `== nil` or an
/// opened existential finds exactly the part that means something.
///
/// The encoding must tell values apart: two different values of the type must
/// never mix the same words (up to a collision of the hash). So a case is
/// mixed before its payload, and an opened existential's type before its
/// value.
package protocol _ValueHashing {
    /// Mixes the value of this type at `pointer` into `hash`, reading it through
    /// typed Swift; `false` when some part of it cannot be hashed, and the whole
    /// value must go unhashed.
    ///
    /// Nonisolated, as everything that runs a plan is (see
    /// ``ValueHashPlans``): a conformance on a view, which is isolated to the
    /// main actor, declares its witness `nonisolated`.
    static func _mixValueHash(at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans) -> Bool
}

// MARK: - Actions

/// A value whose closures are all actions: run when something happens to it —
/// a press, a choice — and never read to size it. A `Button` is the example:
/// its action is a closure, made afresh, with a context of its own, each time
/// the body that makes the button runs, and it never moves the button by a
/// cell.
///
/// The measure memo's key leaves such a type's closures out
/// (``RenderCache/MeasureKey/valueHash``): a button made again within a pass
/// — by a body that runs once for a measure and again for the draw, which
/// measures its children too — missed for nothing but its new closure, and was
/// measured afresh from its `AnyView` down to its core (H-99c). SwiftUI does
/// not compare an action either. Every other memo the value hash keys — the bodies
/// a walk keeps, a container's resolved children, a layout's composition —
/// still mixes them: what those serve is drawn, and a draw registers the action
/// it holds, which must be the one the view was given, not one an earlier
/// evaluation in the pass made.
///
/// Only the type's own stored fields of function type, or of an optional of
/// one; a closure in a field of another type is that type's to declare. A
/// closure that builds content (a `ForEach`'s, a `GeometryReader`'s) is not an
/// action, and a type holding one must not conform.
package protocol _SizedWithoutItsActions {}

// MARK: - Markers

/// The words the typed steps mix to say which case they read — distinct from
/// one another so `nil` and a `.some` whose payload hashes to nothing, or two
/// branches over one value, never mix the same words.
enum ValueHashMark {
    static let none: UInt64 = 0x6E6F_6E65_0000_0001
    static let some: UInt64 = 0x736F_6D65_0000_0002
    static let firstBranch: UInt64 = 0x6272_616E_6368_0001
    static let secondBranch: UInt64 = 0x6272_616E_6368_0002
}

// MARK: - Optional

extension Optional: _ValueHashing {
    /// `nil` is a marker and nothing else; `.some` is a marker, then the
    /// payload by its own plan, where it lies — at the start of the optional.
    ///
    /// The case is read by `== nil`, never from the bytes: an optional whose
    /// `nil` is spelled in its payload's spare values (`String?`, a closure's,
    /// `Color?`) leaves the rest of the payload as it was when `nil` is stored
    /// in place, so no fixed choice of bytes says which case it is and holds
    /// nothing undefined. The plan reads a whole optional without asking this
    /// where its bytes are always all written — see `ValueHashPlanBuilder`.
    package static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        if unsafe isNone(pointer.assumingMemoryBound(to: Self.self).pointee) {
            hash = HashFold.mix(hash, ValueHashMark.none)
            return true
        }
        hash = HashFold.mix(hash, ValueHashMark.some)
        return unsafe plans.mix(at: pointer, type: Wrapped.self, into: &hash)
    }
}

// MARK: - UUID

/// Its sixteen bytes, through the public `uuid` tuple, whatever Foundation keeps
/// them in. Its storage is Foundation's to change, and does: swift-foundation on
/// the Swift 6.5 development toolchain holds them in a fixed-size array, a
/// metadata kind the walk does not read (0x308), so a view holding a UUID
/// bypassed the value hash there. The tuple is sixteen `UInt8`s, every byte
/// written.
extension UUID: _ValueHashing {
    package static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        unsafe withUnsafeBytes(of: pointer.assumingMemoryBound(to: Self.self).pointee.uuid) { bytes in
            hash = unsafe HashFold.mix(hash, bytes.loadUnaligned(as: UInt64.self))
            hash = unsafe HashFold.mix(hash, bytes.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
        }
        return true
    }
}

// MARK: - String

// The `Grid` slug case: DEBUG-BODIES.
/// Its UTF-8 code units and their count, not its bytes. A string of more than
/// fifteen code units keeps them in a buffer of its own, and its bytes are that
/// buffer's address: two equal strings made apart, as a body makes a `Text`'s
/// each time it runs, hashed apart, unless the allocator happened to hand the
/// second the first one's freed buffer. So whether a view holding one was
/// served from a memo was the allocator's choice, and an optimised build, which
/// frees sooner, was served where a debug build was not: `Stress
/// --check-counts` ran the `Grid` cells holding a 16-character slug 20 times
/// in a debug build and 11 in a release one, where every other cell ran 11 in
/// both. A string of fifteen or fewer is held inline, and
/// hashed the same either way.
///
/// Not Unicode equivalence, which `==` is: a composed `é` and a decomposed one
/// hash apart, which costs a miss, never a wrong answer. Equal code units are
/// the same string whatever holds them, so what a hit serves is always the
/// same string's.
///
/// Not every string, though: one of more than ``ValueHashPlans/stringCodeUnitsHashed`` code
/// units, or one whose units are not kept together (an `NSString` bridged
/// lazily), is hashed by its bytes, as every string was. Its address costs two
/// words where its units would cost every lookup its length, and a string that
/// long is seldom one a body makes afresh: it is the app's, read each time.
extension String: _ValueHashing {
    package static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        let utf8 = unsafe pointer.assumingMemoryBound(to: Self.self).pointee.utf8
        if utf8.count <= ValueHashPlans.stringCodeUnitsHashed,
            let mixed = utf8.withContiguousStorageIfAvailable({
                unsafe HashFold.mixCodeUnits(UnsafeRawBufferPointer($0), into: hash)
            })
        {
            hash = mixed
            return true
        }
        // Its bytes, after a word no count of units can be, so that no string
        // hashed by its units mixes the words one hashed by its bytes does.
        hash = HashFold.mix(hash, .max)
        hash = unsafe HashFold.mix(hash, pointer.loadUnaligned(as: UInt64.self))
        hash = unsafe HashFold.mix(hash, pointer.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
        return true
    }
}

extension ValueHashPlans {
    /// The most UTF-8 code units a string is hashed by (``String/_mixValueHash(at:into:plans:)``):
    /// a long paragraph's worth, 128 words of mixing at most.
    static let stringCodeUnitsHashed = 1024
}

extension HashFold {
    /// `units`' count, then the units eight to a word, little-endian, the last
    /// word filled out with zeros: the count says where the units end, so `"a"`
    /// and `"a\0"` mix different words. Sixteen bytes at a time go to two chains
    /// that run side by side, the second from a constant seed and through the
    /// finaliser before it joins the first: joined by a plain mix, `(even ^ odd)`
    /// times a prime, chains that start alike cancel, and every short string, with
    /// whatever was mixed before it, would hash the same.
    fileprivate static func mixCodeUnits(_ units: UnsafeRawBufferPointer, into hash: UInt64) -> UInt64 {
        var even = mix(hash, UInt64(units.count))
        var odd: UInt64 = 0x9E37_79B9_7F4A_7C15
        var offset = 0
        while offset + 16 <= units.count {
            even = mix(even, UInt64(littleEndian: unsafe units.loadUnaligned(fromByteOffset: offset, as: UInt64.self)))
            odd = mix(odd, UInt64(littleEndian: unsafe units.loadUnaligned(fromByteOffset: offset + 8, as: UInt64.self)))
            offset += 16
        }
        var hash = mix(even, finalize64(odd))
        if offset + 8 <= units.count {
            hash = mix(hash, UInt64(littleEndian: unsafe units.loadUnaligned(fromByteOffset: offset, as: UInt64.self)))
            offset += 8
        }
        guard offset < units.count else { return hash }
        var word: UInt64 = 0
        var shift: UInt64 = 0
        while offset < units.count {
            word |= UInt64(unsafe units[offset]) << shift
            shift += 8
            offset += 1
        }
        return mix(hash, word)
    }
}

// MARK: - Arrays

// The mailbox `List` case: ARRAY-HASH.
/// Its count and its elements, each by its element type's plan, not its bytes.
/// An array's bytes are its buffer's address, so two equal arrays made apart,
/// as a body makes `Array(items.enumerated())` for a `ForEach` each time it
/// runs, hashed apart, unless the allocator happened to hand the second the
/// first one's freed buffer: whether a view holding one was served from a memo
/// was the allocator's choice, as it was for a string (above). Half of why
/// `Stress --check-counts` ran the mail client's mailbox `List` one more time
/// in a debug build than in a release one, which frees sooner (`mail-idle
/// open`, 8155 bodies against 8154): the other half is the
/// `ForEach`'s content closure, which captures a count, so its context is a
/// new allocation each time too, and a closure can only be its address. With
/// the closure capturing nothing, a debug build ran 8154 with this and 8155
/// without it.
///
/// Elements of plain data, every byte defined and none after one as padding,
/// are one run of bytes; any other element type's plan runs element by
/// element. Nothing calls an element's `==` or `hash(into:)`: what is mixed is
/// what the plan reads, so a class instance in one is still its address.
///
/// Not every array, as not every string: one of more than
/// ``ValueHashPlans/arrayElementsHashed`` elements, one of a type that bypasses, or one with
/// an element that cannot be hashed (an existential whose payload bypasses), is
/// hashed by its bytes, as every array was, after a word no count can be. Its
/// address costs a word where its elements would cost every lookup their
/// number, and an array that long is seldom one a body makes afresh: it is the
/// app's, read each time. (A lazily bridged `NSArray`, which only an array of
/// Objective-C objects can be, is copied out to be read.)
///
/// A comparison (``ValueComparison``) reads it as it did: by its `==` where
/// its element is `Equatable`, else by its buffer's identity
/// (``_ComparedByItsFields``).
extension Array: _ValueHashing, _ComparedByItsFields {
    package static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        unsafe plans.mixElements(at: pointer, as: Self.self, into: &hash)
    }
}

/// As an array is.
extension ContiguousArray: _ValueHashing, _ComparedByItsFields {
    package static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        unsafe plans.mixElements(at: pointer, as: Self.self, into: &hash)
    }
}

/// As an array is, after its start index: two slices of equal elements at
/// different indices are `==`, but a body that reads `slice.indices` draws
/// them differently.
extension ArraySlice: _ValueHashing, _ComparedByItsFields {
    package static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        let startIndex = unsafe pointer.assumingMemoryBound(to: Self.self).pointee.startIndex
        hash = HashFold.mix(hash, UInt64(bitPattern: Int64(startIndex)))
        return unsafe plans.mixElements(at: pointer, as: Self.self, into: &hash)
    }
}

extension ValueHashPlans {
    /// The most elements an array is hashed by (``Swift/Array/_mixValueHash(at:into:plans:)``):
    /// a screenful of rows several times over.
    static let arrayElementsHashed = 256

    /// The array, contiguous array or slice of type `Elements` at `pointer`: its
    /// elements (``ValueHashPlans/mixElements(_:into:)``) where it has no more than
    /// ``arrayElementsHashed`` and they can be, else its bytes, after `.max`, which
    /// no count of elements is, so no array hashed by its elements mixes the words
    /// one hashed by its bytes does. Every byte of the three is defined: a buffer's
    /// reference, and a slice's base address and bounds beside it.
    fileprivate func mixElements<Elements: RandomAccessCollection>(
        at pointer: UnsafeRawPointer, as _: Elements.Type, into hash: inout UInt64
    ) -> Bool {
        let elements = unsafe pointer.assumingMemoryBound(to: Elements.self).pointee
        if elements.count <= Self.arrayElementsHashed {
            var mixed = hash
            // `nil` outside: no contiguous storage; inside: elements it cannot read.
            // The array keeps its elements where their digest is kept by.
            let owner: Any? = elements.count >= Self.elementsDigestedFrom ? elements : nil
            let read: Bool?? = elements.withContiguousStorageIfAvailable {
                unsafe mixElements($0, keeping: owner, into: &mixed)
            }
            switch read {
            case .some(.some(true)):
                hash = mixed
                return true
            case .some(.some(false)):
                return false
            default:
                break
            }
        }
        hash = HashFold.mix(hash, .max)
        unsafe HashFold.mixDefinedRun(pointer, from: 0, count: MemoryLayout<Elements>.size, into: &hash)
        return true
    }
}

extension Optional {
    /// Whether `value` is `nil`, borrowed: no copy of the payload, and no retain
    /// of one.
    @inline(__always)
    static func isNone(_ value: borrowing Self) -> Bool {
        value == nil
    }
}

// MARK: - Existentials

/// How the value hash opens an existential field: through its static type,
/// loaded as that type and opened by Swift, never by reading the container.
///
/// The static types this module can name are opened directly — a typed load
/// and Swift's own opening, a few nanoseconds — and so is any a plan table was
/// given a ``ValueHashOpener`` for: TUI's style protocols, which a view
/// holds in every `.buttonStyle(_:)`. Any other (`any P` an app declares) is
/// loaded as its static type through a metatype and opened by casting to the
/// dynamic type `type(of:)` finds: a box for the `Any` and a dynamic cast,
/// measured at 2.2% of a `menus` frame when TUI's styles went this way.
/// Every way mixes the same words — the payload's type, then the payload by
/// its plan — so which one a table uses changes what a hash costs, never what
/// it is.
enum ExistentialField: CustomStringConvertible {
    case any
    case view
    case equatable
    case hashable
    case palette
    case opener(any ValueHashOpener.Type)
    case other(Any.Type)

    /// The opener for a field whose static type is `type`, an existential,
    /// given the openers a plan table was made with.
    init(_ type: Any.Type, openers: [ObjectIdentifier: any ValueHashOpener.Type] = [:]) {
        if type == Any.self {
            self = .any
        } else if type == (any View).self {
            self = .view
        } else if type == (any Equatable).self {
            self = .equatable
        } else if type == (any Hashable).self {
            self = .hashable
        } else if type == (any Palette).self {
            self = .palette
        } else if let opener = openers[ObjectIdentifier(type)] {
            self = .opener(opener)
        } else {
            self = .other(type)
        }
    }

    var description: String {
        switch self {
        case .any: "any"
        case .view: "view"
        case .equatable: "equatable"
        case .hashable: "hashable"
        case .palette: "palette"
        case .opener(let opener): "opened by \(opener.existential)"
        case .other(let type): "cast from \(type)"
        }
    }

    /// Mixes the existential at `pointer` into `hash`: its payload's dynamic
    /// type, then the payload by that type's plan.
    func mix(at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans) -> Bool {
        switch self {
        case .any:
            return unsafe plans.mixOpenedAny(pointer.assumingMemoryBound(to: Any.self).pointee, into: &hash)
        case .view:
            return unsafe plans.mixOpenedView(pointer.assumingMemoryBound(to: (any View).self).pointee, into: &hash)
        case .equatable:
            return unsafe plans.mixOpenedEquatable(
                pointer.assumingMemoryBound(to: (any Equatable).self).pointee, into: &hash)
        case .hashable:
            return unsafe plans.mixOpenedHashable(
                pointer.assumingMemoryBound(to: (any Hashable).self).pointee, into: &hash)
        case .palette:
            return unsafe plans.mixOpenedPalette(
                pointer.assumingMemoryBound(to: (any Palette).self).pointee, into: &hash)
        case .opener(let opener):
            return unsafe opener.mix(at: pointer, into: &hash, plans: plans)
        case .other(let staticType):
            return unsafe plans.mixExistential(at: pointer, staticType: staticType, into: &hash)
        }
    }
}

extension ValueHashPlans {
    // The 2,000-deep `AnyView` overflow: a debug build, 2026-09-28.
    /// Mixes `value` — an existential's payload, opened — as its type, then its
    /// value by that type's plan.
    ///
    /// The type is mixed because the payload's bytes alone do not carry it: the
    /// same eight bytes are `5 as Int` and `5 as UInt`, and a `Text` and a
    /// `Divider` whose structs held the same bytes would be one key.
    ///
    /// `false`, unhashed, when the stack is running out (``StackGuard``). This is
    /// the one place the hash recurses as deep as a VALUE goes rather than as
    /// deep as a type is written: a payload can hold another existential — an
    /// `AnyView` of a stack holding an `AnyView` … — to whatever depth the value
    /// was built to. The measure that asked has its own guard, but asks for the
    /// whole subtree's hash before it descends: an `AnyView` chain 2,000 deep,
    /// which the measure truncates, overflowed the stack in the hash (a debug
    /// build). A value too deep to hash is measured unkeyed — and the
    /// measure descends anyway, under its own guard — so giving up here is not a
    /// truncation, and is not counted as one (`StackGuard.truncationCount`, which
    /// a harness reads as "the tree was cut short"). The floor it compares with
    /// is the stack guard's, read by the entry that began this hash
    /// (``ValueHashPlans/armStackCheck()``): the guard's state is the main
    /// actor's, and nothing here is isolated to it.
    ///
    /// `package`, for a ``ValueHashOpener`` of a module above this one.
    package func mixOpened<Payload>(_ value: Payload, into hash: inout UInt64) -> Bool {
        guard hasStackHeadroom else {
            #if TUI_VALUE_HASH_CENSUS
            census.noteStepBypass("too deep to hash: the stack ran low at \(Payload.self)")
            #endif
            noteStackRanShort()
            return false
        }
        hash = HashFold.mix(hash, UInt64(UInt(bitPattern: ObjectIdentifier(Payload.self))))
        return mixValue(value, into: &hash)
    }

    // The openers below each take the existential as a CONSTRAINED generic
    // parameter, which is what makes Swift open it: passed to an unconstrained one
    // (`mixOpened`'s), `any View` binds the parameter to `any View` itself, and the
    // payload's type is never seen (measured on 6.2.4: `any P` → `P`, `Any` → `Any`).

    /// ``mixOpened(_:into:)`` for an `any View`, opened.
    fileprivate func mixOpenedView<Payload: View>(_ value: Payload, into hash: inout UInt64) -> Bool {
        mixOpened(value, into: &hash)
    }

    /// ``mixOpened(_:into:)`` for an `any Equatable`, opened.
    fileprivate func mixOpenedEquatable<Payload: Equatable>(
        _ value: Payload, into hash: inout UInt64
    ) -> Bool {
        mixOpened(value, into: &hash)
    }

    /// ``mixOpened(_:into:)`` for an `any Hashable`, opened.
    fileprivate func mixOpenedHashable<Payload: Hashable>(
        _ value: Payload, into hash: inout UInt64
    ) -> Bool {
        mixOpened(value, into: &hash)
    }

    /// ``mixOpened(_:into:)`` for an `any Palette`, opened.
    fileprivate func mixOpenedPalette<Payload: Palette>(
        _ value: Payload, into hash: inout UInt64
    ) -> Bool {
        mixOpened(value, into: &hash)
    }

    /// ``mixOpened(_:into:)`` for an `Any`, which no constraint can open:
    /// `_openExistential` does.
    fileprivate func mixOpenedAny(_ value: Any, into hash: inout UInt64) -> Bool {
        func opened<Payload>(_ payload: Payload) -> Bool {
            mixOpened(payload, into: &hash)
        }
        return _openExistential(value, do: opened)
    }

    /// An existential of a static type the value hash has no direct opener for:
    /// loaded as that type, found through its metatype.
    fileprivate func mixExistential(
        at pointer: UnsafeRawPointer, staticType: Any.Type, into hash: inout UInt64
    ) -> Bool {
        #if TUI_VALUE_HASH_CENSUS
        census.noteCastOpen(staticType)
        #endif
        func loaded<Existential>(_: Existential.Type) -> Bool {
            unsafe mixDynamic(pointer.assumingMemoryBound(to: Existential.self).pointee, into: &hash)
        }
        return _openExistential(staticType, do: loaded)
    }

    /// `value`, an existential held as a generic parameter, opened to its dynamic
    /// type: `type(of:)` over it as `Any` finds that type, and a cast to it
    /// unwraps the payload. (Opening the `Any` would find the existential's own
    /// type again, not its payload's.)
    private func mixDynamic<Existential>(_ value: Existential, into hash: inout UInt64) -> Bool {
        func cast<Payload>(_: Payload.Type) -> Bool {
            guard let payload = value as? Payload else {
                #if TUI_VALUE_HASH_CENSUS
                census.noteStepBypass("an existential whose payload did not cast to \(Payload.self)")
                #endif
                return false
            }
            return mixOpened(payload, into: &hash)
        }
        return _openExistential(type(of: value as Any), do: cast)
    }
}

// MARK: - Openers

/// Opens the existentials of one static type directly, for a plan table: a
/// protocol of a module above this one, which the value hash cannot name —
/// TUI's `ButtonStyle`, say, held by every `.buttonStyle(_:)`'s modifier.
/// Without one, such a field is opened by a cast (``ExistentialField``).
///
/// ``mix(at:into:plans:)`` is handed the field's address, loads it as
/// ``existential`` and passes it to a generic function CONSTRAINED to the
/// protocol, which is what makes Swift open it, and that calls
/// ``ValueHashPlans/mixOpened(_:into:)`` with the payload — the same words the cast
/// would have mixed. (Passed to an unconstrained one, an existential binds the
/// parameter to itself, and its payload's type is never seen.) A test holds
/// every opener TUI registers to the cast's answer. Nonisolated, as every step
/// is: a witness isolated to the main actor would check the executor on every
/// call (see ``ValueHashPlans``).
///
/// A plan table holds openers as metatypes: a caseless enum conforms, and the
/// table keeps no closure — nothing it must release, and a step that copies
/// one out of its list retains nothing. A closure taking the field's address
/// would make every type holding one unsafe (strict memory safety).
package protocol ValueHashOpener {
    /// The existential's static type.
    static var existential: Any.Type { get }

    /// Mixes the existential of type ``existential`` at `pointer` into `hash`,
    /// opened; `false` when its payload cannot be hashed.
    static func mix(at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans) -> Bool
}

// MARK: - Colours

/// A colour's value: a trivial non-generic enum, public and `@frozen`, so every
/// module builds it knowing its layout — see `_AllBytesDefined`. Declared here
/// because the colour's own module does not depend on the protocol's.
extension Color.ColorValue: _AllBytesDefined {}
