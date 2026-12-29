//  🖥️ TUI — A Terminal UI framework for Swift
//  EnumPayloads.swift
//
//  An enum's current case and its payload, reached in place: the case read
//  and the payload projected out and put back through the enum's value
//  witnesses, so the property walk can write what `update()` changed into the
//  payload, as SwiftUI does (decisions-DYNP B-DYNP-1).
//
//  Two runtime layouts are read here, both part of Swift's stable ABI:
//
//  - The value witness table, a pointer stored one word before a type's
//    metadata. An enum's table extends the common one with three functions
//    after its eight functions, two sizes and two 32-bit fields:
//    `getEnumTag`, `destructiveProjectEnumData` and
//    `destructiveInjectEnumTag` (swift/ABI/ValueWitness.def). Each takes the
//    value's address and the metadata, and the tag where it writes one.
//  - The enum's field descriptor (`FieldDescriptors`): one record per case,
//    by tag, each with a flags word (bit 0: the case is `indirect`), its
//    payload's mangled type (absent for an empty case), and its name. The
//    mangled type is resolved where it lies (`FieldDescriptors.declaredType`),
//    so a payload's type is known before any value holding it is read.
//
//  The runtime is never asked to copy a payload whose declared type it may lay
//  out apart from how the payload is stored (``PayloadPlan/mayBeStoredApart(_:)``):
//  `case typed(Int.Type, String)` stores its `String` at 0, the metatype in
//  no bytes, and the runtime, which takes the payload as the tuple
//  `(Int.Type, String)` with the metatype a pointer, copies a `String` from
//  bytes 8..<24 of a 16-byte payload. `Mirror` crashes so on that enum
//  (macOS 15.8.3, Swift 6.2.4's runtime, with and without ASan; H-77,
//  UNSAFE-1); the walk asked it the same, once per case, to learn the
//  payload's type.
//
//  The value witnesses are `swiftcc` functions, called here through a C
//  function type. Measured on macOS arm64 only
//  (`Tools/SwiftUIProbes/Swift runtime layouts/vwt.swift`, for a native enum, a generic one instantiated
//  at run time and the standard library's `Optional`). On Linux, arm64 and
//  x86_64, it is reasoned, not measured: for two pointers and a 32-bit
//  integer `swiftcc` passes the arguments in the C argument registers and
//  returns in the C return register, and a witness takes no `self`, error or
//  async context, the only parameters it gives registers of their own. On
//  WebAssembly an indirect call checks the callee's signature, which a
//  `swiftcc` one does not match: there the walk falls back to a copy of the
//  payload the runtime makes, and what `update()` changes there is not written
//  back. On Windows arm64 it is measured (2026-11-16, Swift 6.3.3, the
//  enum-payload tests of DynamicPropertyDiscoveryTests, which failed while
//  Windows fell back to the copy); on Windows x86_64 it is reasoned as for
//  Linux, the Microsoft x64 convention passing the three in RCX, RDX and R8
//  for C and `swiftcc` alike. An `arm64e` build, which
//  TUI does not make, would have to authenticate the table's signed
//  function pointers before calling them.
//
//  Created by Wade Tregaskis
//  License: MIT

/// An enum type's case witnesses and its cases, as the property walk needs
/// them.
@MainActor
final class EnumCasesPlan {
    /// One of the enum's cases.
    struct Case {
        /// The case's name.
        let label: String
        /// Whether its payload lives in a box that every copy of the enum
        /// shares (`indirect`).
        let isIndirect: Bool
        /// Whether it has a payload.
        let hasPayload: Bool
        /// The payload's declared type — a tuple where it holds several
        /// values — or `nil` for a case without one, or one whose type did
        /// not resolve.
        let payloadType: Any.Type?
    }

    /// The enum's value witnesses, or `nil` where they are not called (see
    /// the file's header).
    let witnesses: EnumWitnesses?
    /// The cases, by tag, or `nil` when the enum's field descriptor could not
    /// be read.
    let cases: [Case]?
    /// Whether a case's payload may be laid out by the runtime apart from
    /// how it is stored (``PayloadPlan/mayBeStoredApart(_:)``): the case
    /// cannot then be read through a copy the runtime makes of its payload.
    let hasPayloadStoredApart: Bool
    /// What each payload case's payload is planned as, by tag: planned on the
    /// first value seen holding that case, as planning a payload may plan this
    /// enum again (an `indirect` case holding one of its own type).
    private var payloads: [PayloadPlan?] = []

    init(_ type: Any.Type) {
        witnesses = EnumWitnesses(type)
        cases = Self.enumCases(of: type)
        hasPayloadStoredApart =
            cases?.contains { $0.payloadType.map(PayloadPlan.mayBeStoredApart) ?? false } ?? false
    }

    /// The plan for the payload of the case with `tag`.
    func payload(tag: UInt32) -> PayloadPlan {
        let index = Int(tag)
        if index < payloads.count, let known = payloads[index] { return known }
        let plan = PayloadPlan(declaredType: cases.flatMap { index < $0.count ? $0[index].payloadType : nil })
        while payloads.count <= index { payloads.append(nil) }
        payloads[index] = plan
        return plan
    }
}

/// What the walk does with one case's payload: a tuple's elements each by
/// its position, or the payload as one value at position 0.
@MainActor
struct PayloadPlan {
    /// The payload's declared type.
    let declaredType: Any.Type?
    /// The elements of a tuple payload, or `nil`.
    let elements: FieldsPlan?
    /// The payload as one value, when it is not a tuple.
    let single: SlotPlan?

    init(declaredType: Any.Type?) {
        self.declaredType = declaredType
        guard let declaredType, !Self.mayBeStoredApart(declaredType) else {
            elements = nil
            single = nil
            return
        }
        if RuntimeFields.Kind(of: declaredType) == .tuple {
            elements = PropertyPlans.payloadPlan(of: declaredType)
            single = nil
        } else {
            elements = nil
            single = PropertyPlans.slot(declaredType)
        }
    }

    /// Whether the walk does nothing with this payload.
    var isNone: Bool {
        if let elements { return elements.steps.isEmpty }
        return single?.isNone ?? true
    }

    /// Whether the runtime may lay a payload of declared type `type` out
    /// apart from how the compiler stored it, so the walk must neither read
    /// it at the runtime's offsets nor have the runtime copy it: a metatype
    /// (one of one type, `Int.Type`, is stored THIN, in no bytes, and the
    /// runtime reports a pointer), or a tuple, an optional or a fixed-size
    /// array holding one, whose layout the runtime works out from its
    /// elements'. A struct's or an enum's layout is its own, whatever it
    /// holds. The value hash refuses the same
    /// (`ValueHashPlanBuilder.Bypass.layoutUnknown`), every metatype with it,
    /// as nothing typed tells a thin one from a class's. Such a payload is
    /// walked not at all: a property beside a metatype in a case is not
    /// updated.
    static func mayBeStoredApart(_ type: Any.Type) -> Bool {
        switch RuntimeFields.Kind(of: type) {
        case .metatype:
            true
        case .tuple:
            RuntimeFields.fields(of: type).contains { mayBeStoredApart($0.type) }
        case .optional:
            (type as? any _ElementTypesProviding.Type)?.elementTypes.first.map(mayBeStoredApart) ?? true
        case .fixedArray:
            RuntimeFields.fixedArray(type).map { mayBeStoredApart($0.element) } ?? true
        default:
            false
        }
    }
}

/// An enum type's value witnesses for its case: read, project, inject.
///
/// It keeps the type and reads each witness from the type's value-witness
/// table at the call, two loads, rather than keeping the function pointers:
/// a C function over raw addresses is of an unsafe type, and storage of one
/// would make every type holding these witnesses unsafe in turn (strict
/// memory safety).
struct EnumWitnesses {
    private typealias GetTag = @convention(c) (UnsafeRawPointer, UnsafeRawPointer) -> UInt32
    private typealias Project = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> Void
    private typealias Inject = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeRawPointer) -> Void

    private let type: Any.Type

    /// `type`'s witnesses, or `nil` on a platform where they are not called.
    init?(_ type: Any.Type) {
        #if arch(wasm32)
            return nil
        #else
            self.type = type
        #endif
    }

    /// The type's metadata.
    private var metadata: UnsafeRawPointer {
        // A metatype's address is data, which `-deduplicate` never moves; read, not compared.
        // swiftlint:disable:next function_address_identity
        unsafe unsafeBitCast(type, to: UnsafeRawPointer.self)
    }

    /// The enum witness `index` (0 get tag, 1 project, 2 inject) of the
    /// type's value-witness table, the word before its metadata.
    private func witness(_ index: Int) -> UnsafeRawPointer {
        let word: Int = MemoryLayout<Int>.size
        let table = unsafe metadata.load(fromByteOffset: -word, as: UnsafeRawPointer.self)
        // Eight functions, `size` and `stride`, then `flags` and
        // `extraInhabitantCount`, two 32-bit fields: the enum's three follow.
        let offset: Int = 10 * word + 8 + index * word
        return unsafe table.load(fromByteOffset: offset, as: UnsafeRawPointer.self)
    }

    /// The tag of the case the enum at `address` holds.
    func tag(at address: UnsafeRawPointer) -> UInt32 {
        unsafe unsafeBitCast(witness(0), to: GetTag.self)(address, metadata)
    }

    /// Leaves the enum at `address` holding only its payload, at its start:
    /// the case's bits the payload shares are cleared until
    /// ``injectTag(_:at:)`` puts them back.
    func projectPayload(at address: UnsafeMutableRawPointer) {
        unsafe unsafeBitCast(witness(1), to: Project.self)(address, metadata)
    }

    /// Puts the case `tag` back into the enum at `address`, whose payload
    /// ``projectPayload(at:)`` projected.
    func injectTag(_ tag: UInt32, at address: UnsafeMutableRawPointer) {
        unsafe unsafeBitCast(witness(2), to: Inject.self)(address, tag, metadata)
    }
}

extension EnumCasesPlan {
    /// `type`'s cases, by tag, from its field descriptor — or `nil` if it has
    /// none to read.
    nonisolated private static func enumCases(of type: Any.Type) -> [Case]? {
        guard let records = unsafe FieldDescriptors.records(ofValueType: type) else { return nil }
        var cases: [Case] = []
        unsafe cases.reserveCapacity(records.count)
        for unsafe record in unsafe records {
            let name = unsafe record.name.map { unsafe String(cString: $0.assumingMemoryBound(to: CChar.self)) }
            unsafe cases.append(
                Case(
                    label: name ?? "", isIndirect: record.flags & 1 != 0, hasPayload: record.mangledTypeName != nil,
                    payloadType: FieldDescriptors.declaredType(of: record, in: type)))
        }
        return cases
    }
}

/// An enum's current case, as the runtime's reflection reads it: never
/// through a `customMirror`.
enum EnumCases {
    /// The name of the case of the enum at `address` — `""` for a case with
    /// no payload — and a copy of its payload. Never of an enum
    /// ``EnumCasesPlan/hasPayloadStoredApart``, whose copy the runtime may
    /// make at the wrong layout.
    static func current<Enum>(at address: UnsafeMutableRawPointer, as _: Enum.Type) -> (label: String, payload: Any?) {
        let value = unsafe address.assumingMemoryBound(to: Enum.self).pointee
        guard RuntimeChildren.count(of: value, as: Enum.self) > 0 else { return ("", nil) }
        let child = RuntimeChildren.child(of: value, as: Enum.self, at: 0)
        return (child.name ?? "", child.value)
    }
}
