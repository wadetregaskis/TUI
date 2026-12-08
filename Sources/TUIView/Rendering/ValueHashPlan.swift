//  🖥️ TUI — A Terminal UI framework for Swift
//  ValueHashPlan.swift
//
//  One type's value-hash plan — which of its bytes the value hash reads, and
//  which parts it reads through typed Swift instead — and the walk that
//  builds it from the runtime's field metadata.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// How the value hash reads one type's values: the runs of bytes every value
/// defines, and the parts only typed Swift can read. Built once per type, from
/// the type alone (``ValueHashPlanBuilder``), and kept by ``ValueHashPlans``,
/// which files its parts in lists of its own and runs it from those: this is
/// the plan as a test or the census reads it (``ValueHashPlans/plan(for:)``).
package struct ValueHashPlan {
    /// What the hot path branches on.
    package enum Shape: UInt8, Sendable {
        /// Every byte of every value is defined and says something: the value
        /// is hashed as it lies, word by word — exactly the loop the hash used
        /// before plans, at the same cost.
        case dense
        /// Some bytes are never defined (padding between fields): loads over
        /// the runs that are.
        case runs
        /// Some part needs typed Swift to read — an optional's case, a
        /// conditional's branch, an existential's payload — beside any runs.
        case steps
        /// The type holds something the hash cannot read without reading bytes
        /// a value may leave undefined: a payload enum that has not opted in, a
        /// constrained existential, a type the runtime cannot describe. A memo
        /// measures such a value every time and keeps nothing: a lost hit,
        /// never a wrong answer.
        case bypass
    }

    /// A run of bytes every value defines, `[offset, offset + count)`.
    package struct Run: Equatable, Sendable {
        package let offset: Int
        package let count: Int

        package var range: Range<Int> { offset..<(offset + count) }
    }

    /// A part read through typed Swift, at `offset`. An offset and metatypes
    /// only, so copying one out of the table's list retains nothing.
    struct Step {
        enum Action {
            /// The type reads itself: ``_ValueHashing``.
            case typed(any _ValueHashing.Type)
            /// An existential field, opened through its static type.
            case existential(ExistentialField)
            /// An action of a ``_SizedWithoutItsActions`` type: its `count`
            /// bytes, or, for an optional one, `optional`'s typed step — and
            /// nothing at all in a measure's key (``ValueHashPlans/armStackCheck(leavingOutActions:)``).
            case action(count: Int, optional: (any _ValueHashing.Type)?)
        }

        let offset: Int
        let action: Action
    }

    package let shape: Shape
    /// `MemoryLayout.size` of the type.
    package let size: Int
    /// The defined runs, in offset order; all of `0..<size` when dense.
    let runs: [Run]
    /// The typed steps, in offset order.
    let steps: [Step]
    /// Why the type bypasses, naming the field that made it — for a test and
    /// the census; `nil` unless ``shape`` is ``Shape/bypass``.
    package let bypassReason: String?

    /// The defined runs, as ranges — what a test compares.
    package var definedRanges: [Range<Int>] { runs.map(\.range) }

    /// Each step's offset and what it reads, as text — what a test compares.
    package var stepDescriptions: [String] {
        steps.map { step in
            switch step.action {
            case .typed(let type): "\(step.offset): \(type)"
            case .existential(let field): "\(step.offset): existential \(field)"
            case .action(let count, nil): "\(step.offset): action of \(count) bytes"
            case .action(_, let optional?): "\(step.offset): action \(optional)"
            }
        }
    }
}

// MARK: - The builder

// The weak-existential and `Optional` layouts were measured on 2026-09-28.
/// Builds a type's ``ValueHashPlan`` from the runtime's field metadata
/// (``RuntimeFields`` — the walk the type walk rests on too), with no instance
/// of the type: what is read is decided by the type, the same for every value.
///
/// The rules, kind by kind:
/// - **Struct / tuple**: each field in turn, at its offset, flattened into the
///   plan — a nested struct's fields become this plan's runs and steps. A gap
///   between two fields is skipped only if it is exactly the next field's
///   alignment padding (`next.offset == roundUp(end, next.alignment)`); any
///   other gap, an overlap, or fields that end short of the type's size bypass,
///   because something the metadata does not describe is there. A struct that
///   lists no fields but has a size had its field metadata stripped (the
///   runtime answers as if it had none): bypass. A field of type `()` bypasses
///   too — how a runtime before 6.4 reports noncopyable storage, which the type
///   walk refuses for the same reason. Any other field of no size is skipped,
///   wherever it is reported. In a struct imported from C, ANY gap bypasses:
///   the importer's field list leaves out bitfields, so a gap shaped like
///   padding may be a field's bytes.
/// - **A field held weakly or unowned**: its bytes, never loaded as its
///   declared type — its storage is a reference the runtime manages. A weak
///   class-bound existential's `nil` writes its witness-table word too, as
///   zero: measured assigned in place over a scribbled word and initialised,
///   at -Onone and -O (Swift 6.2.4, arm64).
/// - **Builtins, class references, existential metatypes, functions** (both
///   words of a closure): their bytes, all defined. Addresses, so equal
///   values built apart can differ, which costs a miss, never a wrong answer.
///   x87's `Float80` (x86): the ten bytes a store writes, not the six after
///   them.
/// - **An action**: a function-typed field, or an optional of one, of a
///   struct that is ``_SizedWithoutItsActions``: a step of its own, which
///   mixes the field as the rules above and below would, except in a
///   measure's hash, which leaves it out.
/// - **A metatype** (`Int.Type`, `(any P).Type`, a class's): bypass, and so
///   does an optional or a tuple holding one — never a typed step, which
///   would load it at the runtime's layout. Swift stores a metatype that has
///   only one value THIN, in no bytes at all, wherever its type is written
///   out: a field `Int.Type` takes none, `Int.Type?` one tag byte, and a tuple
///   holding either is laid out so. Where it may hold more than one value — a
///   class's, a type parameter's — it is a pointer. The runtime reports the
///   pointer's layout for every one of them (`Int.Type?` eight bytes, and in
///   `(UInt8, Int.Type?)` the optional at offset 8, where the stored tuple
///   has it at 1), and nothing typed tells a class's metatype from another's
///   — so no layout the plan could read is known to be the stored one. A
///   tuple that bypasses for ANY reason counts as holding one: the walk stops
///   at the element that stopped it, which may lie before a metatype it never
///   reached (`(AppChoice, Int.Type)?`, 64-bit: stored, the enum's 17 bytes,
///   `nil` in its tag; as the runtime lays it out, `nil` in the metatype's
///   word at 24 — padding, as stored).
/// - **An enum of one byte or none**: its bytes — every write of a one-byte
///   value writes the byte.
/// - **`_AllBytesDefined`** (TUICore: a non-generic, trivial enum only ever built
///   where its layout is known): its bytes.
/// - **`Optional`**: whole bytes where every value's are all written, measured —
///   a payload with no spare values, so `nil` has a tag byte of its own and
///   the payload is zero-filled, over a payload that is itself dense
///   (`Int?`, `Date?`); or a payload that is ONE builtin, reference,
///   existential metatype of one word (`Any.Type`: no witness tables) or
///   one-byte enum, whose spare values `nil` writes whole (`Bool?`, a class
///   reference's; not `[Int]?`, whose array is a typed step). Not a
///   fixed-size array of two or more such scalars, read as one run: it lends
///   its optional the spare values of its
///   first element only, so `nil` writes that one and leaves the rest
///   (`InlineArray<2, Bool>?`). `OptionalWholeBytesTests` measures both in the
///   suite. Otherwise a typed step: `== nil`, then the payload's own plan
///   (`String?`, `[Int]?`, a closure's, `Color?`).
/// - **``_ValueHashing``** (`ConditionalView`, `Optional`, TUI's payload
///   enums; `String`, by its code units rather than its buffer's address,
///   `Array`, `ContiguousArray` and `ArraySlice`, by their elements, and
///   `UUID`): a typed step. A comparison reads an array by its kind's rules
///   (`_ComparedByItsFields`).
/// - **An opaque existential** (`any P`, `Any`): a typed step that loads it as
///   its static type and opens it — see ``ExistentialField``. Never its
///   container's words: the unused ones are undefined, and a boxed payload's
///   box address says nothing about the payload.
/// - **A fixed-size array** (an `InlineArray`'s storage): its elements by their
///   own plan at the element's stride — one run of bytes for the whole array
///   where the element is all bytes with no padding after it; element by element
///   (at most ``fixedArrayElementLimit``) otherwise.
/// - **Anything else**: bypass — a payload enum that has not opted in (an
///   app's, a generic one such as `Result`), a constrained existential (a
///   kind of its own, `.extendedExistential`, the walk does not describe),
///   any unknown kind.
@unsafe struct ValueHashPlanBuilder {
    /// Lists a type's stored fields: ``RuntimeFields/fields(of:)``, which a
    /// test replaces to see a type whose metadata was stripped bypass.
    typealias FieldLister = (Any.Type) -> [RuntimeFields.Field]

    /// One part of a plan, at an offset from the start of the planned type.
    @unsafe enum Item {
        case bytes(offset: Int, count: Int, leaf: Leaf)
        case step(ValueHashPlan.Step)
        /// What a comparison reads through something other than bytes: only
        /// when ``comparing``.
        case compared(offset: Int, ValueComparison.Field)
    }

    /// What a run of bytes is, for the optional rule's "one leaf" test.
    enum Leaf {
        /// A builtin: an integer, a float, a pointer, a buffer's reference.
        case builtin
        case reference
        /// An existential metatype of one word (`Any.Type`,
        /// `AnyObject.Type`): a pointer to a type's metadata, and nothing
        /// else. Never a metatype of one type (`Int.Type`), which bypasses.
        case metatype
        /// An enum of one byte or none.
        case smallEnum
        /// Anything else, including several leaves read together.
        case other

        /// Whether an optional of this leaf, alone, spells `nil` in spare
        /// values it writes whole, where it is a word or less (the builder
        /// checks the size: a builtin can be wider). Not a
        /// closure's (`nil` writes its first word, not its context), not an
        /// existential metatype's with witness tables (`nil` writes its
        /// metadata word, not them).
        var nilWritesItWhole: Bool {
            switch self {
            case .builtin, .reference, .metatype, .smallEnum: true
            case .other: false
            }
        }
    }

    /// Why a type cannot be planned: the path to what stopped it, and what.
    struct Bypass: Error {
        let reason: String
        /// Whether what stopped it may not even lie as the runtime lays it
        /// out — a metatype, which a struct may store in no bytes at all, or
        /// a tuple the walk did not see the whole of, which may hold one after
        /// what stopped it. An optional of such a thing bypasses with it
        /// rather than falling back to its typed step, which would load it at
        /// the runtime's layout. Kept as it leaves a struct too, though a
        /// struct's own layout is always the stored one: an optional of a
        /// struct holding a metatype could take its typed step, and all it
        /// would hash is a `nil` — the `.some` payload bypasses.
        var layoutUnknown = false
    }

    let listFields: FieldLister
    /// The openers the table was made with, by the static type they open.
    let openers: [ObjectIdentifier: any ValueHashOpener.Type]
    /// Whether this walk is for a ``ValueComparison``, not a hash: a field
    /// goes by what it means to compare (``describeForComparison(_:at:path:into:)``)
    /// before it goes by these rules, and everything else about the walk, what
    /// it refuses above all, is the same walk.
    let comparing: Bool

    init(
        listFields: @escaping FieldLister = { RuntimeFields.fields(of: $0) },
        openers: [any ValueHashOpener.Type] = [], comparing: Bool = false
    ) {
        unsafe self.init(
            listFields: listFields,
            openers: Dictionary(
                openers.map { (ObjectIdentifier($0.existential), $0) }, uniquingKeysWith: { first, _ in first }),
            comparing: comparing)
    }

    private init(
        listFields: @escaping FieldLister, openers: [ObjectIdentifier: any ValueHashOpener.Type], comparing: Bool
    ) {
        unsafe self.listFields = listFields
        unsafe self.openers = openers
        unsafe self.comparing = comparing
    }

    /// Whether every byte of every value of `type` is defined and read whole:
    /// plain data (`_isPOD`) whose hash plan is one run over all of it — never
    /// padding, a payload enum or a typed step. What a comparison may compare
    /// by its bytes (``describeForComparison(_:at:path:into:)``).
    func readsWhole(_ type: Any.Type) -> Bool {
        guard unsafe Self.isTrivial(type) else { return false }
        let hashing = unsafe Self(listFields: listFields, openers: openers, comparing: false)
        guard case .success(let items) = unsafe hashing.items(for: type) else { return false }
        return unsafe Self.coversWhole(items, size: Self.layout(of: type).size)
    }

    /// The parts of `type`'s plan, or why it bypasses.
    func items(for type: Any.Type) -> Result<[Item], Bypass> {
        var items: [Item] = unsafe []
        do {
            try unsafe describe(type, at: 0, path: .root(type), into: &items)
            return unsafe .success(items)
        } catch let bypass as Bypass {
            return unsafe .failure(bypass)
        } catch {
            return unsafe .failure(Bypass(reason: "\(type): \(error)"))
        }
    }

    /// Appends the parts of a value of `type` lying at `base` to `items`.
    ///
    /// `path` names where in the planned type this value lies, for a bypass's
    /// reason — see ``PlanPath``.
    private func describe(
        _ type: Any.Type, at base: Int, path: PlanPath, into items: inout [Item]
    ) throws {
        if unsafe comparing, try unsafe describeForComparison(type, at: base, path: path, into: &items) { return }
        let layout = unsafe Self.layout(of: type)
        guard layout.size > 0 else {
            // Nothing to read, but a dynamic property of no size can still read
            // anything, however many structs of no size it lies in.
            if unsafe comparing {
                for field in unsafe listFields(type) {
                    try unsafe describe(field.type, at: base, path: .field(path, field), into: &items)
                }
            }
            return
        }
        let kind = RuntimeFields.Kind(of: type)
        if kind == .optional {
            try unsafe describeOptional(type, at: base, size: layout.size, path: path, into: &items)
            return
        }
        #if !(os(Windows) || os(Android)) && (arch(i386) || arch(x86_64))
        if type == Float80.self {
            // x87's 80-bit float: a store writes ten bytes of the sixteen it
            // occupies, and the six after them are never written.
            unsafe items.append(.bytes(offset: base, count: 10, leaf: .builtin))
            return
        }
        #endif
        if let typed = type as? any _ValueHashing.Type {
            if unsafe !comparing {
                unsafe items.append(.step(.init(offset: base, action: .typed(typed))))
                return
            }
            // An array compares by its fields, as it did before it was hashed
            // by its elements.
            guard type is any _ComparedByItsFields.Type else {
                throw Bypass(reason: "\(path): \(type) has no comparison")
            }
        }
        if type is any _AllBytesDefined.Type {
            guard kind == .enum, unsafe Self.isTrivial(type), unsafe !Self.isGeneric(type) else {
                throw Bypass(reason: "\(path): marked _AllBytesDefined, but not a trivial non-generic enum")
            }
            unsafe items.append(.bytes(offset: base, count: layout.size, leaf: .other))
            return
        }
        try unsafe describe(kind, type, at: base, size: layout.size, path: path, into: &items)
    }

    /// ``describe(_:at:path:into:)`` for a type that has not opted in to
    /// anything: by its kind alone.
    private func describe(
        _ kind: RuntimeFields.Kind, _ type: Any.Type, at base: Int, size: Int, path: PlanPath,
        into items: inout [Item]
    ) throws {
        switch kind {
        case .struct:
            try unsafe describeFields(of: type, at: base, size: size, path: path, into: &items)
        case .tuple:
            // The walk stops at the first element that bypasses, so one that
            // lies before a metatype hides it — and a tuple's layout, unlike a
            // struct's, is the runtime's, worked out from its elements'. An
            // optional around it must not fall back to its typed step.
            do {
                try unsafe describeFields(of: type, at: base, size: size, path: path, into: &items)
            } catch var bypass as Bypass {
                bypass.layoutUnknown = true
                throw bypass
            }
        case .class, .foreignClass, .objcClassWrapper:
            unsafe items.append(.bytes(offset: base, count: size, leaf: .reference))
        case .metatype:
            throw Bypass(
                reason: "\(path): a metatype, \(type), which a struct may store in no bytes", layoutUnknown: true)
        case .existentialMetatype where unsafe size == MemoryLayout<UnsafeRawPointer>.size:
            // `Any.Type`, `AnyObject.Type`: a metatype with no witness tables,
            // one pointer — and so a metatype for the optional rule.
            unsafe items.append(.bytes(offset: base, count: size, leaf: .metatype))
        case .function where unsafe comparing:
            unsafe items.append(.compared(offset: base, .opaque))
        case .existentialMetatype, .function:
            unsafe items.append(.bytes(offset: base, count: size, leaf: .other))
        case .opaque:
            unsafe items.append(.bytes(offset: base, count: size, leaf: .builtin))
        case .enum where size <= 1:
            unsafe items.append(.bytes(offset: base, count: size, leaf: .smallEnum))
        case .enum:
            throw Bypass(reason: "\(path): a payload enum, \(type)")
        case .existential:
            if unsafe comparing { throw Bypass(reason: "\(path): an existential, \(type), has no comparison") }
            unsafe items.append(.step(.init(offset: base, action: .existential(ExistentialField(type, openers: openers)))))
        case .fixedArray:
            try unsafe describeFixedArray(type, at: base, size: size, path: path, into: &items)
        default:
            throw Bypass(reason: "\(path): a kind the walk does not know (\(kind))")
        }
    }

    // Owner's ruling O-26 (2026-11-21); the measurement is in
    // `Documentation/SwiftUI parity/POD-COMPARE`.
    /// What a comparison reads of `type` other than by the rules a hash goes by:
    /// `true` when that is all there is to it. In this order: a field the walk
    /// binds says nothing in its bytes, and is skipped; a `Binding` is `.opaque`;
    /// another dynamic property is unknown, and refused; a type that reads
    /// itself (an optional's case, a conditional's branch) does, if what it
    /// holds can be compared; and an `Equatable` type has its own `==`,
    /// whatever its fields would say — unless it is plain data every byte of
    /// which is defined (``readsWhole(_:)``): its bytes, whatever its `==` says.
    /// SwiftUI's rule, measured: `-0.0` after `0.0` differs, a NaN is the same.
    private func describeForComparison(
        _ type: Any.Type, at base: Int, path: PlanPath, into items: inout [Item]
    ) throws -> Bool {
        if type is any _BoundFromTheWalk.Type { return true }
        if type is any _ComparedOpaquely.Type {
            unsafe items.append(.compared(offset: base, .opaque))
            return true
        }
        if type is any DynamicProperty.Type { throw Bypass(reason: "\(path): a dynamic property, \(type)") }
        if let typed = type as? any _ValueComparing.Type {
            var held: [Item] = unsafe []
            for payload in typed.comparedPayloads { try unsafe describe(payload, at: 0, path: .unwrapped(path), into: &held) }
            unsafe items.append(.compared(offset: base, .typed(typed)))
            return true
        }
        if let equatable = type as? any Equatable.Type {
            if unsafe readsWhole(type) {
                unsafe items.append(.bytes(offset: base, count: Self.layout(of: type).size, leaf: .other))
            } else {
                unsafe items.append(.compared(offset: base, .equatable(equatable)))
            }
            return true
        }
        return false
    }

    /// The most elements of a fixed-size array whose element is not all bytes that a
    /// plan describes one by one: a plan is kept for the life of the table, and this
    /// bounds what one type can make it hold.
    static let fixedArrayElementLimit = 256

    /// An `InlineArray`'s storage: its elements, each by its own plan, at the
    /// element's stride — the gap after each is the element's own alignment padding.
    /// An element read whole as bytes, with no padding after it, makes the whole
    /// array one run of bytes, whatever its count. That run is the element's
    /// leaf only for one element: two or more are not one scalar to the
    /// optional rule, whose `nil` writes the first element's spare value and
    /// leaves the others' bytes as they were.
    private func describeFixedArray(
        _ type: Any.Type, at base: Int, size: Int, path: PlanPath, into items: inout [Item]
    ) throws {
        guard let (count, element) = RuntimeFields.fixedArray(type) else {
            throw Bypass(reason: "\(path): a fixed-size array whose metadata does not match its layout")
        }
        let layout = unsafe Self.layout(of: element)
        // Swift's stride: the size rounded up to the alignment, and never zero.
        let stride = max(1, (layout.size + layout.alignment - 1) / layout.alignment * layout.alignment)
        var first: [Item] = unsafe []
        try unsafe describe(element, at: 0, path: .element(path, 0), into: &first)
        if case .bytes(0, layout.size, let leaf)? = unsafe first.first, unsafe first.count == 1, layout.size == stride {
            unsafe items.append(.bytes(offset: base, count: size, leaf: count == 1 ? leaf : .other))
            return
        }
        guard unsafe count <= Self.fixedArrayElementLimit else {
            throw Bypass(reason: "\(path): a fixed-size array of \(count) elements that are not all bytes")
        }
        for index in 0..<count {
            try unsafe describe(element, at: base + index * stride, path: .element(path, index), into: &items)
        }
    }

    /// A struct's or tuple's fields, in offset order, with the gaps between
    /// them proved to be alignment padding.
    ///
    /// Not in a struct imported from C: its field list is the one the importer
    /// wrote, which leaves out what Swift cannot declare — bitfields above all
    /// — without a trace, so a gap exactly the shape of alignment padding may
    /// hold a field's bytes. There, any gap bypasses, padding or not.
    private func describeFields(
        of type: Any.Type, at base: Int, size: Int, path: PlanPath, into items: inout [Item]
    ) throws {
        let fields = unsafe listFields(type).sorted { $0.offset < $1.offset }
        guard !fields.isEmpty else { throw Bypass(reason: "\(path): no field metadata") }
        var end = 0
        // Asked only at a gap, and once: it prints the type's qualified name.
        var importedFromC: Bool?
        // A comparison already reads a closure as opaque.
        let actionsNeverSize = unsafe !comparing && type is any _SizedWithoutItsActions.Type
        for field in fields {
            guard field.type != Void.self else {
                throw Bypass(reason: "\(PlanPath.field(path, field)): storage reported as ()")
            }
            let fieldLayout = unsafe Self.layout(of: field.type)
            // Nothing to read, and no byte of its own: where a layout is fixed
            // at compile time, the runtime reports a field of no size at
            // offset 0, whatever was declared before it.
            if fieldLayout.size == 0 {
                // A dynamic property of no size can still read anything.
                if unsafe comparing { try unsafe describe(field.type, at: base, path: .field(path, field), into: &items) }
                continue
            }
            guard field.offset >= end else {
                throw Bypass(reason: "\(PlanPath.field(path, field)): overlaps the field before")
            }
            if field.offset > end {
                guard unsafe field.offset == Self.roundUp(end, to: fieldLayout.alignment) else {
                    throw Bypass(reason: "\(PlanPath.field(path, field)): a gap before it that is not alignment padding")
                }
                if importedFromC == nil { importedFromC = unsafe Self.isImportedFromC(type) }
                guard importedFromC == false else {
                    throw Bypass(reason: "\(PlanPath.field(path, field)): a gap before it, in a struct imported from C")
                }
            }
            if actionsNeverSize, let action = unsafe Self.action(field.type, size: fieldLayout.size) {
                unsafe items.append(.step(.init(offset: base + field.offset, action: action)))
            } else if field.isStrong {
                try unsafe describe(field.type, at: base + field.offset, path: .field(path, field), into: &items)
            } else {
                unsafe items.append(.bytes(offset: base + field.offset, count: fieldLayout.size, leaf: .other))
            }
            end = field.offset + fieldLayout.size
        }
        guard end == size else { throw Bypass(reason: "\(path): its fields end at \(end), not at \(size)") }
    }

    /// The step that mixes a field of `type`, `size` bytes, of a
    /// ``_SizedWithoutItsActions`` type, when it is an action: a function, all
    /// of whose bytes are defined, or an optional of one, which mixes as an
    /// optional does (``describeOptional(_:at:size:path:into:)``: a closure's
    /// `nil` writes its first word, not its context). `nil` for any other.
    private static func action(_ type: Any.Type, size: Int) -> ValueHashPlan.Step.Action? {
        switch RuntimeFields.Kind(of: type) {
        case .function:
            return .action(count: size, optional: nil)
        case .optional:
            guard let wrapped = (type as? any _ElementTypesProviding.Type)?.elementTypes.first,
                RuntimeFields.Kind(of: wrapped) == .function, let typed = type as? any _ValueHashing.Type
            else { return nil }
            return .action(count: size, optional: typed)
        default:
            return nil
        }
    }

    /// Where `field` lies, under `parent`'s path. A tuple's unlabelled
    /// elements are already named `.0`, `.1`, ….
    /// Whether `type` was imported from C: `__C` — the module Swift files
    /// every imported declaration under — leads its qualified name, as does
    /// `__C_Synthesized`, for the types the importer makes up.
    private static func isImportedFromC(_ type: Any.Type) -> Bool {
        String(reflecting: type).hasPrefix("__C")
    }

    /// An optional: whole bytes where every value's are all written, else a
    /// typed step. See the type's rules.
    private func describeOptional(
        _ type: Any.Type, at base: Int, size: Int, path: PlanPath, into items: inout [Item]
    ) throws {
        guard let wrapped = (type as? any _ElementTypesProviding.Type)?.elementTypes.first,
            let typed = type as? any _ValueHashing.Type
        else { throw Bypass(reason: "\(path): an optional the walk cannot open") }
        let wrappedSize = unsafe Self.layout(of: wrapped).size
        var payload: [Item] = unsafe []
        do {
            try unsafe describe(wrapped, at: 0, path: .unwrapped(path), into: &payload)
            // A tag byte of its own, over a payload every byte of which is
            // defined: `nil` zero-fills the payload.
            if size == wrappedSize + 1, unsafe Self.coversWhole(payload, size: wrappedSize) {
                unsafe items.append(.bytes(offset: base, count: size, leaf: .other))
                return
            }
            // One scalar of a word or less, whose spare values spell `nil`,
            // written whole. Not a wider builtin (an executor's two words):
            // only scalars of a word or less are measured to be.
            if size == wrappedSize, wrappedSize <= MemoryLayout<UInt>.size, unsafe payload.count == 1,
                case .bytes(0, wrappedSize, let leaf) = unsafe payload[0], leaf.nilWritesItWhole
            {
                unsafe items.append(.bytes(offset: base, count: size, leaf: leaf))
                return
            }
        } catch let bypass as Bypass where bypass.layoutUnknown {
            // Not even the optional's own layout is known to be the stored
            // one: its typed step would load it at the runtime's.
            throw bypass
        } catch {
            // A payload the plan cannot read: the typed step reads the case,
            // and hashes a `nil` whatever its payload's type.
        }
        unsafe items.append(.step(.init(offset: base, action: .typed(typed))))
    }

    /// Whether `items` are runs of bytes, and nothing else, covering
    /// `0..<size` without a gap.
    static func coversWhole(_ items: [Item], size: Int) -> Bool {
        var end = 0
        for unsafe item in unsafe items {
            guard case .bytes(let offset, let count, _) = unsafe item, offset == end else { return false }
            end += count
        }
        return end == size
    }

    static func roundUp(_ value: Int, to alignment: Int) -> Int {
        (value + alignment - 1) / alignment * alignment
    }

    static func layout(of type: Any.Type) -> (size: Int, alignment: Int) {
        func measure<T>(_: T.Type) -> (size: Int, alignment: Int) {
            (MemoryLayout<T>.size, MemoryLayout<T>.alignment)
        }
        return _openExistential(type, do: measure)
    }

    /// Whether `type` is generic, or nested in a generic type: its qualified
    /// name carries arguments. Asked only of a type marked
    /// `_AllBytesDefined`, once per table; a name holding a `<` of its own
    /// (a raw identifier) is taken for generic, the safe side.
    private static func isGeneric(_ type: Any.Type) -> Bool {
        String(reflecting: type).contains("<")
    }

    private static func isTrivial(_ type: Any.Type) -> Bool {
        func trivial<T>(_: T.Type) -> Bool { _isPOD(T.self) }
        return _openExistential(type, do: trivial)
    }
}

// The runaway release build: Swift 6.2.4, 2026-09-30.
/// Where in a planned type the walk is, named for a bypass's reason and only
/// then: naming it demangles a type's name and reads its fields' names back from
/// the runtime, work a plan that does not bypass never needs.
///
/// A value, not the closure it was. `describe` recurses through four sites — a
/// struct's fields, an optional's payload, and a fixed-size array's first
/// element and each element — and each passed a closure literal capturing the
/// path above it. The optimizer specializes a function for a closure literal it
/// is handed, and each specialized copy of this recursion held the same four
/// literals to specialize again: once the fixed-size array added its two, a
/// release build of TUIView ran the compiler past 6 GB in forty seconds and
/// on into tens of GB (Swift 6.2.4; a debug build does not specialize, and
/// never showed it). A value gives it nothing to specialize.
private indirect enum PlanPath: CustomStringConvertible {
    /// The planned type itself.
    case root(Any.Type)
    /// A stored field of the value at the path.
    case field(Self, RuntimeFields.Field)
    /// The payload of the optional at the path.
    case unwrapped(Self)
    /// An element of the fixed-size array at the path.
    case element(Self, Int)

    var description: String {
        switch self {
        case .root(let type):
            "\(type)"
        case .field(let parent, let field):
            // A tuple's elements are named `.0`, `.1`, … already.
            field.name.hasPrefix(".") ? "\(parent)\(field.name)" : "\(parent).\(field.name)"
        case .unwrapped(let parent):
            "\(parent)!"
        case .element(let parent, let index):
            "\(parent)[\(index)]"
        }
    }
}
