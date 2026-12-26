//  🖥️ TUI — A Terminal UI framework for Swift
//  ForEach.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation

/// A view that generates views from a collection of data.
///
/// `ForEach` iterates over a collection and creates a view for each
/// element. The collection elements must be `Identifiable` or an
/// explicit ID key path must be provided.
///
/// ## Rendering
///
/// Inside a container, `ForEach` is transparent: `resolveChildViews` asks it
/// for one `ChildView` per element — each of the views of a row of several
/// — and the stack lays those out as its own siblings, so a `ForEach` in a
/// `VStack` is indistinguishable from writing the rows out by hand.
///
/// Used as an entire `body` — which is how Apple's own `ForEach`
/// documentation writes it — it stacks its elements vertically itself, via
/// its ``Renderable`` conformance. That case is NOT reached through a
/// container, because `body` is a `@ViewBuilder` block and `buildBlock` of a
/// single element returns it unchanged; before the conformance existed the
/// renderer fell through to its empty-buffer branch and such a view drew
/// nothing at all.
///
/// # Example with Identifiable
///
/// ```swift
/// struct Item: Identifiable {
///     let id: String
///     let name: String
/// }
///
/// let items = [Item(id: "1", name: "One"), Item(id: "2", name: "Two")]
///
/// VStack {
///     ForEach(items) { item in
///         Text(item.name)
///     }
/// }
/// ```
///
/// # Example with explicit ID key path
///
/// ```swift
/// let names = ["Anna", "Bob", "Clara"]
///
/// VStack {
///     ForEach(names, id: \.self) { name in
///         Text(name)
///     }
/// }
/// ```
///
/// `ForEach` is not only a view: as in SwiftUI it also computes a table's rows,
/// and it is a view exactly when what it computes is one. It is main-actor
/// isolated as a whole, as it was when its `View` conformance said so.
nonisolated public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content> {
    /// The collection of underlying identified data the loop creates its
    /// content from.
    public var data: Data

    // Module split step A3: `@usableFromInline` for the `@inlinable` initialiser.
    /// The key path to the unique ID of each element, when the loop was given
    /// one: `nil` where ``directID`` reads the ID.
    ///
    /// Not made where it is not needed: `\Data.Element.id` names a protocol
    /// requirement of a type known only at run time, so a key path to it is
    /// made from its pattern, its types looked up by their mangled names,
    /// every time the loop is made — and a loop is made again with every body
    /// that holds it, as a tree of table rows makes one for every open branch
    /// on every pass. Only ``elementID(of:)`` reads either.
    ///
    /// `@usableFromInline`, like ``directID``, for the `@inlinable`
    /// ``init(storing:id:content:)``.
    @usableFromInline let idKeyPath: KeyPath<Data.Element, ID>?

    /// Reads an element's ID directly, when the initializer knew what reads
    /// it — `\.id` of an `Identifiable` element, or `\.self` — and `nil` when
    /// only ``idKeyPath`` says; see ``elementID(of:)``.
    @usableFromInline let directID: ((Data.Element) -> ID)?

    /// Builds the view for one element, called as each row is needed.
    public var content: (Data.Element) -> Content

    /// The `.onMove(perform:)` row-reorder action, if attached: `(source
    /// offsets, destination offset)`. `nil` unless a `.onMove` modifier set it.
    /// Read by an enclosing editable `List` (see ``DynamicViewContentActions``).
    package var onMoveAction: ((IndexSet, Int) -> Void)?

    /// The `.onDelete(perform:)` row-delete action, if attached: `(offsets to
    /// delete)`. `nil` unless a `.onDelete` modifier set it.
    package var onDeleteAction: ((IndexSet) -> Void)?

    /// The `.dropDestination(for:action:)` insertion action, if attached:
    /// `(insertion index, payloads)`. Type-erased so `ForEach` need not carry
    /// the payload type; the erased pair is `(accepts, perform)`.
    var dropInsertion: (accepts: (Any) -> Bool, perform: (Int, [Any]) -> Void)?

    // Module split step A3: `@inlinable`, so it is specialised across modules.
    /// Stores the loop. Every kind of content's own initializers delegate here;
    /// declared so that no memberwise initializer exists beside them.
    ///
    /// `@inlinable`, not only `@usableFromInline`, because it is generic: the
    /// public initializers inlined into another module would otherwise call it
    /// unspecialised.
    @inlinable
    package init(
        storing data: Data, id: KeyPath<Data.Element, ID>, content: @escaping (Data.Element) -> Content
    ) {
        self.data = data
        self.idKeyPath = id
        self.directID = nil
        self.content = content
    }

    /// Stores a loop whose elements' IDs `directID` reads: an `Identifiable`
    /// element's `id`, or the element itself. No key path is made
    /// (``idKeyPath``).
    @inlinable
    package init(
        storing data: Data, directID: @escaping (Data.Element) -> ID, content: @escaping (Data.Element) -> Content
    ) {
        self.data = data
        self.idKeyPath = nil
        self.directID = directID
        self.content = content
    }

    /// `element`'s ID.
    ///
    /// Asked of every row of every frame — its identity, its key, its
    /// selection value. A key-path projection walks the path at run time, with
    /// generic-metadata lookups in this unspecialised code: about 4% of a frame
    /// of the `scrolleager` scenario. An `Identifiable` element's `id` read
    /// directly is a witness call.
    @MainActor package func elementID(of element: Data.Element) -> ID {
        if let directID { return directID(element) }
        // Each initializer sets one of the two.
        guard let idKeyPath else { preconditionFailure("A ForEach is given an ID key path or reads its IDs directly") }
        return element[keyPath: idKeyPath]
    }
}

@MainActor extension ForEach: View where Content: View {
    /// Creates a ForEach with an explicit ID key path.
    ///
    /// - Parameters:
    ///   - data: The collection to iterate over.
    ///   - id: The key path to the unique ID of each element.
    ///   - content: The closure that creates the view for each element.
    @inlinable
    nonisolated public init(
        _ data: Data,
        id: KeyPath<Data.Element, ID>,
        @ViewBuilder content: @escaping (Data.Element) -> Content
    ) {
        self.init(storing: data, id: id, content: content)
    }

    /// Never called — a container resolves `ForEach` into its elements, and a
    /// `ForEach` drawn on its own goes through ``renderToBuffer(context:)``.
    ///
    /// - Important: Accessing this property directly will crash at runtime.
    public var body: Never {
        fatalError("ForEach renders via Renderable, or is resolved into child views")
    }

    /// The rows' answer: they are laid out as the enclosing container's own
    /// children, so a guide in any of them can be one that container reports.
    public static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }

    /// The rows' answer: they are laid out as a row's own children, side by
    /// side, so any of them may state a spacing the row resolves.
    public static var _statesSpacingPreference: Bool { Content._statesSpacingPreference }

    /// A loop is its rows (``View/_handsOverChildren``).
    public static var _handsOverChildren: Bool { true }
}

// MARK: - Reading the Data

@MainActor extension ForEach where Content: View {
    /// The collection this loop iterates, as it stands in `context`: the one
    /// place a walk that has a context reads ``data``.
    ///
    /// For almost every loop it is ``data`` itself. The exception is a loop
    /// whose collection can only be produced with a context —
    /// `ForEach(subviews:)` and `ForEach(sections:)` iterate the members of a
    /// view, and a view's members have identities only under the scope they
    /// resolve in, which an `init` does not have — and it is resolved here
    /// (``ContextResolvedCollection``).
    ///
    /// The walks that have no context read ``data`` directly, and so does
    /// `List`'s row family, whose windowed path asks `listRowCount` and
    /// `listRowID(at:rowsPerElement:)` without one — its eager `extractListRows(context:)` must
    /// count the same rows, so it reads the same collection. A collection that
    /// needs a context is empty until resolved, so any of those walks sees no
    /// rows rather than rows it cannot account for.
    func data(in context: RenderContext) -> Data {
        contextResolvedData(in: context) ?? data
    }
}

// MARK: - ForEach rendered on its own

@MainActor extension ForEach: Renderable, Layoutable where Content: View {
    /// Stacks the elements vertically, for the case where nothing above has
    /// resolved them into siblings of their own.
    ///
    /// A container asks `childViews(context:)` first
    /// (`resolveChildViews(from:context:)` tries `ChildViewProvider` before
    /// anything else), so this path is not how a `ForEach` inside a stack
    /// draws. It is how one draws when it is a view's ENTIRE body —
    ///
    /// ```swift
    /// var body: some View {
    ///     ForEach(items) { Text($0.name) }
    /// }
    /// ```
    ///
    /// — which is the shape Apple's own `ForEach` documentation uses, and
    /// which drew nothing at all here: `body` is a `@ViewBuilder` block, and
    /// `buildBlock` of a single element returns it unchanged, so no container
    /// ever saw it and the renderer fell through to its empty-buffer branch.
    /// The same hole swallowed `ForEach { … }.foregroundStyle(.red)`, a
    /// modifier being opaque to child resolution.
    ///
    /// Vertical is the right default for the same reason `TupleView` stacks
    /// that way: it is what an un-laid-out run of sibling views means here,
    /// and it is what SwiftUI's documented example produces.
    ///
    /// The column of a container with no lazy counterpart (`GroupBox`,
    /// `DisclosureGroup`, a `Section` drawn as one view) is drawn as a lazy
    /// stack past its threshold, in scroll content (`ImplicitColumnWindowing.swift`).
    /// Drawn whole, its rows glide as an eager column's do (`StackGlide`).
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if let column = windowedColumn(context: context) {
            return column.renderAsImplicitColumn(context: context)
        }
        return renderStackedVertically(childViews(context: context), context: context, glides: true)
    }

    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if let column = windowedColumn(context: context) {
            return column.sizeAsImplicitColumn(proposal: proposal, context: context)
        }
        return measureStackedVertically(childViews(context: context), proposal: proposal, context: context)
    }
}

// MARK: - ForEach as a ChildViewProvider

@MainActor extension ForEach: ChildViewProvider where Content: View {
    // Decisions B15: a row of several views hands over each.
    /// Emits one `ChildView` per element so containers (HStack/VStack/ZStack)
    /// can lay each iteration out as its own sibling.
    ///
    /// Without this conformance `resolveChildViews(from:context:)` falls
    /// back to wrapping the whole ForEach as a single child, which would draw
    /// through ``renderToBuffer(context:)`` — correct content, but stacked
    /// vertically whatever the surrounding container wanted. This is what
    /// makes a `ForEach` in an `HStack` a row.
    ///
    /// Each child's identity is keyed by its element's `id` (via
    /// `ViewIdentity/child(erasedType:key:)`), stable across passes AND
    /// across data mutations — reordering the data moves each row's state
    /// with its element.
    ///
    /// A row of several views hands over each of them, as SwiftUI's does
    /// (`rowMembers(of:context:)`); a row of one view —
    /// nearly every row — is one child, built as it always was.
    package func childViews(context: RenderContext) -> [ChildView] {
        let data = data(in: context)
        switch rowShape(sectionWholeness: context.sectionWholeness) {
        case .single: return data.map { makeChild(for: $0, context: context) }
        case .none: return []
        case .fixed, .varying: return data.flatMap { rowMembers(of: $0, context: context) }
        }
    }

    /// Worth remembering for the pass from sixteen rows: below that the
    /// memo's hash and lookup cost about what building the rows does.
    package var childViewsAreWorthMemoising: Bool { data.count >= 16 }

    /// One element's `ChildView` — the single constructor behind both the
    /// eager array and the lazy collection, so the two cannot drift.
    ///
    /// Identity is keyed by the element's ID — NOT its position — so a
    /// row's @State / focus / lifecycle follow the element across
    /// reorders, insertions and removals (SwiftUI's ForEach identity
    /// contract). Positional identity handed every row its neighbour's
    /// state when the data shifted.
    ///
    /// When the element is Equatable, the row is wrapped in a value-memo
    /// keyed by the element (as List does), so a container re-measuring /
    /// re-rendering its children each frame serves an unchanged row from
    /// the cache. `identityType: Content.self` keeps the per-child
    /// identity exactly what it is unwrapped — the memo is identity-
    /// transparent (the wrapper is Renderable, adds no identity).
    /// The stable row identity key for `element`. When the loop's static `ID`
    /// type is `AnyHashable`, prefix the wrapped value's dynamic metatype so
    /// `AnyHashable(5)` and `AnyHashable("5")` never collide on `"5"`.
    private func rowIdentityKey(of element: Data.Element) -> String {
        let id = elementID(of: element)
        if ID.self == AnyHashable.self {
            let erased = AnyHashable(id)
            let tag = String(UInt(bitPattern: ObjectIdentifier(type(of: erased.base))), radix: 36)
            return "#\(tag):\(identityKey(erased.base))"
        }
        return identityKey(id)
    }

    func makeChild(for element: Data.Element, context: RenderContext) -> ChildView {
        let key = rowIdentityKey(of: element)
        // A row carrying an alignment guide is memoised like any other: the
        // memo reports its row's guides, building the row only when a container
        // asks for one (`_MemoizedRow`'s `AlignmentGuideQuerying`). It was
        // handed over bare, which forfeited the memo for every row whose type
        // may hold a guide, whether or not anything asked for one: a menu's
        // rows, each a `Button`, which reports its text baselines, were all
        // drawn again at every Down (`MenuPopupRowWorkTests`).
        // `element as? any Equatable` is a dynamic cast per row per frame, and
        // on `fanout` (2000 rows) it is the second-largest source of
        // `swift_dynamicCast` in the profile at 2.5% — behind the render path's
        // own, which became a static witness (`View._renderSelf`).
        //
        // It cannot get the same treatment, and the reason is worth writing
        // down so it is not re-derived. A static witness works when the type in
        // hand is the generic parameter of the function doing the asking; here
        // the question is about `Data.Element`, and `ForEach` is deliberately
        // unconstrained over it (SwiftUI's is too). A constrained
        // `extension ForEach where Data.Element: Equatable` would compile, but
        // extension methods dispatch STATICALLY — `childViews(context:)` lives
        // in the unconstrained extension and would bind to the unconstrained
        // overload for everyone, silently losing the memo. Caching the answer
        // per element TYPE trades the cast for a dictionary hash, which is not
        // obviously cheaper and is measurably more code.
        //
        // So it stays, and the memo it buys is worth far more than it costs:
        // building the row eagerly instead cost `fanout` 21% of its frame.
        // A row carrying z-index or spacer metadata is handed over bare: the
        // memo wrapper is `Renderable` and opaque, reporting the DEFAULT
        // witness (z-index 0, not-a-spacer), so a `.zIndex()` row lost its
        // ordering in a `ZStack` and a `Spacer()` row lost its flexibility.
        // Each witness is `false` for almost every row in almost every tree,
        // so the memo is forfeited only for the few rows that cannot survive it.
        // A row's spacing preference, like its guides, the memo reports by
        // asking its row (`_MemoizedRow`'s `SpacingPreferenceProviding`).
        let memoisable = !Content._providesZIndex && !Content._isSpacer
        if memoisable, let equatableElement = element as? any Equatable {
            return memoizedChild(keyedBy: equatableElement, element: element, key: key)
        }
        let rowScope = context.withChildIdentity(erasedType: Content.self, key: key)
        let built = observingBodyClosure(of: Self.self, context: rowScope, observesWhenMeasuring: true) { content(element) }
        return ChildView(built, identityType: Content.self, key: key)
    }

    /// The row for `element`, memoised by `rowKey`: the element again, as the
    /// `any Equatable` the cast found, OPENED — so the memo's key is the
    /// element as its own type (`_MemoizedRow<Int, Int, Row>` over a range),
    /// not an `AnyEquatableBox` around it.
    ///
    /// The box compared two keys by opening one and casting the other to its
    /// type, under the memo's own cast of the stored key back to the box: two
    /// casts and an opening per probe, where a key of the element's type is one
    /// cast and its `==`. And a row whose key is a box holds an existential,
    /// which the per-pass memos' value hash must open to hash — every row,
    /// every measure (`fanout`: 8,000 a frame) — where a row keyed by an `Int`
    /// is plain words. Equality is unchanged: the box's `==` was "the same
    /// dynamic type, and equal", and two keys of different types are now rows
    /// of different types, which the memo's cast already tells apart.
    ///
    /// The row's metadata is instantiated from the opened type here, where it
    /// was from `AnyEquatableBox` — this function runs unspecialised either
    /// way (`ForEach` is generic, and its caller in another module), so it was
    /// a runtime lookup already.
    ///
    /// The row view is NOT built here. `_MemoizedRow` takes the element and this
    /// `ForEach`'s content closure and builds the row only if the memo misses —
    /// which, in steady state, it mostly does not. Building it here instead cost
    /// `fanout` 21% of its frame in row views that the very next cache hit
    /// discarded.
    private func memoizedChild<RowKey: Equatable>(
        keyedBy rowKey: RowKey, element: Data.Element, key: String
    ) -> ChildView {
        ChildView(
            _MemoizedRow(element: rowKey, source: element, build: content), identityType: Content.self, key: key)
    }
}

// MARK: - ForEach as a LazyChildViewProvider

@MainActor extension ForEach: LazyChildViewProvider where Content: View {
    // Decisions B15: a row of several views.
    /// The rows as an on-demand collection (Stage 4 of "Locating things
    /// without drawing them"): count and keys come straight from `data` —
    /// O(1) and per-touch respectively, with `content` never invoked — and
    /// a row view is built only when an ordinal is actually subscripted.
    /// `RandomAccessCollection` makes the per-ordinal element access O(1).
    ///
    /// A loop whose rows are each several views of a number its row type says
    /// stays as lazy: its count is the elements' times that number, and a
    /// child's element is its ordinal divided by it. One whose rows vary
    /// builds every row to count them.
    package func childViewCollection(context: RenderContext) -> ChildViewCollection {
        let data = self.data(in: context)
        let loop = self
        switch rowShape(sectionWholeness: context.sectionWholeness) {
        case .single: break
        case .none: return ChildViewCollection(eager: [])
        case .fixed(let perElement):
            func element(_ ordinal: Int) -> Data.Element {
                data[data.index(data.startIndex, offsetBy: ordinal / perElement)]
            }
            return ChildViewCollection(
                count: data.count * perElement,
                key: { loop.rowIdentityKey(of: element($0)) },
                anyID: { AnyHashable(loop.elementID(of: element($0))) },
                dataSignature: listRowsSignature,
                build: { loop.rowMember($0 % perElement, of: element($0), context: context) })
        case .varying:
            let (members, offsets) = allRowMembers(of: data, context: context)
            func element(_ ordinal: Int) -> Data.Element {
                data[data.index(data.startIndex, offsetBy: offsets[ordinal])]
            }
            return ChildViewCollection(
                count: members.count,
                key: { loop.rowIdentityKey(of: element($0)) },
                anyID: { AnyHashable(loop.elementID(of: element($0))) },
                dataSignature: listRowsSignature,
                build: { members[$0] })
        }
        return ChildViewCollection(
            count: data.count,
            // The same box `listRowsSignature` builds, taken once here rather
            // than by a `content as? any WindowedListRowExtractor` at each ask.
            key: { ordinal in
                let element = data[data.index(data.startIndex, offsetBy: ordinal)]
                return loop.rowIdentityKey(of: element)
            },
            anyID: { ordinal in
                let element = data[data.index(data.startIndex, offsetBy: ordinal)]
                return AnyHashable(loop.elementID(of: element))
            },
            // The same box `listRowsSignature` builds, taken once here rather
            // than by a `content as? any WindowedListRowExtractor` at each ask.
            dataSignature: listRowsSignature,
            pureRowBuilder: PureRowBuilder(content),
            build: { ordinal in
                makeChild(for: data[data.index(data.startIndex, offsetBy: ordinal)], context: context)
            })
    }
}

// MARK: - ForEach with Identifiable

extension ForEach where Content: View, Data.Element: Identifiable, ID == Data.Element.ID {
    /// Creates a ForEach for Identifiable elements.
    ///
    /// - Parameters:
    ///   - data: The collection with Identifiable elements.
    ///   - content: The closure that creates the view for each element.
    @inlinable
    public init(
        _ data: Data,
        @ViewBuilder content: @escaping (Data.Element) -> Content
    ) {
        self.init(storing: data, directID: { $0.id }, content: content)
    }
}

// MARK: - ForEach with Range

extension ForEach where Content: View, Data == Range<Int>, ID == Int {
    /// Creates a ForEach over an integer range.
    ///
    /// - Parameters:
    ///   - data: The range, e.g., `0..<10`.
    ///   - content: The closure that creates the view for each index.
    public init(
        _ data: Range<Int>,
        @ViewBuilder content: @escaping (Int) -> Content
    ) {
        self.init(storing: data, directID: { $0 }, content: content)
    }
}

// MARK: - ForEach over a Binding

@MainActor extension ForEach where Content: View {
    /// One `Binding` per element of `data`, each writing back through the
    /// collection binding at its own index.
    ///
    /// Materialised as an array because ``ForEach`` iterates a
    /// `RandomAccessCollection` of elements, and here the ELEMENT is the
    /// binding. That is one small struct per row rather than per visible row —
    /// SwiftUI maps the indices for the same reason — so it costs a walk of the
    /// collection, not a render of it.
    ///
    /// `Array(data)` because a `Binding` to a mutable collection IS a
    /// collection of bindings now (`Binding+Collection.swift`), and that
    /// subscript already carries the out-of-date-index guard this used to spell
    /// out for itself — see it for why an element binding cannot simply
    /// subscript the collection.
    nonisolated static func elementBindings<C>(_ data: Binding<C>) -> [Binding<C.Element>]
    where C: MutableCollection, C: RandomAccessCollection {
        Array(data)
    }
}

extension ForEach where Content: View {
    /// Creates a ForEach over a *binding* to a collection, handing each element
    /// to `content` as a `Binding` — SwiftUI's `ForEach($items) { $item in … }`.
    ///
    /// This is what a row of editable controls needs. A `Toggle` takes a
    /// `Binding<Bool>`, so a row built from a plain element value has nothing
    /// to bind to; the alternatives are an index-keyed lookup (`$flags[i]`,
    /// which works but re-couples the row to its position) or a hand-rolled
    /// `Binding(get:set:)` per row.
    ///
    /// ```swift
    /// @State private var options = [Option(name: "Verbose", enabled: false)]
    ///
    /// ForEach($options) { $option in
    ///     Toggle(option.name, isOn: $option.enabled)
    /// }
    /// ```
    ///
    /// Note what this does NOT rescue: `$dictionary[key]` is a
    /// `Binding<Value?>`, and `$dictionary[key, default: x]` cannot form a key
    /// path at all, because the `default:` parameter is an autoclosure and key
    /// path subscripts need `Hashable` arguments. Both are true of SwiftUI too,
    /// verbatim — for a dictionary, build the `Binding(get:set:)` explicitly.
    public init<C>(
        _ data: Binding<C>,
        @ViewBuilder content: @escaping (Binding<C.Element>) -> Content
    )
    where
        C: MutableCollection, C: RandomAccessCollection, C.Element: Identifiable,
        Data == [Binding<C.Element>], ID == C.Element.ID
    {
        self.init(Self.elementBindings(data), id: \.wrappedValue.id, content: content)
    }

    /// Creates a ForEach over a binding to a collection whose elements are
    /// identified by a key path rather than `Identifiable` — SwiftUI's
    /// `ForEach($items, id: \.name) { $item in … }`.
    ///
    /// The key path names a property of the ELEMENT, as it does in SwiftUI, not
    /// of the binding; it is rebased through `wrappedValue` here so callers
    /// never write `\.wrappedValue.something`.
    nonisolated public init<C>(
        _ data: Binding<C>,
        id: KeyPath<C.Element, ID>,
        @ViewBuilder content: @escaping (Binding<C.Element>) -> Content
    )
    where C: MutableCollection, C: RandomAccessCollection, Data == [Binding<C.Element>] {
        self.init(
            Self.elementBindings(data),
            id: (\Binding<C.Element>.wrappedValue).appending(path: id),
            content: content)
    }
}
