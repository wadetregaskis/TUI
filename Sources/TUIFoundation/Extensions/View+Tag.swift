//  🖥️ TUI — A Terminal UI framework for Swift
//  View+Tag.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Tagged View

/// A view that carries a hashable tag value.
///
/// `_TaggedView` is produced by the ``View/tag(_:includeOptional:)`` modifier.
/// It renders transparently as its wrapped content; the tag is metadata
/// consumed by container views — ``Picker``, through its content's members' container values,
/// and a ``List``'s rows, through `View.staticListRowID(ordinal:as:)` for a
/// statically-built one and `ForEach`'s own `rowID(at:)` for a looped one (by
/// way of `FlattenedRowIDs` when the loop shares its container with other
/// rows) — to associate a view with a selection value.
///
/// - Important: Framework infrastructure. Created by
///   ``View/tag(_:includeOptional:)``; do not instantiate directly.
nonisolated struct _TaggedView<Content: View>: View {
    /// The tag value, type-erased.
    package let tagValue: AnyHashable

    /// Whether the tag also matches a selection of the tag's OPTIONAL type.
    ///
    /// See ``View/tag(_:includeOptional:)`` for what the two answers mean and
    /// why `true` is what an untagged call has always done here.
    package let includeOptional: Bool

    /// The wrapped content view.
    package let content: Content

    @MainActor var body: some View {
        content
    }

    /// Static witness: a tag is a container value — see
    /// ``View/_providesContainerValues``.
    @MainActor static var _providesContainerValues: Bool { true }
}

// MARK: - Re-checked as a row

// Option C; RECHECK-FIELDS.
/// Equal when its content is, and its tag is the same value of the same type
/// (`AnyHashable/isSameValue(as:)`) with the same `includeOptional`: all a
/// tag draws from, and all a list or a picker reads of it. So a tagged row,
/// `Text(name).tag(id)` in a `List(selection:)` or a picker's options, is
/// `Equatable` when its content is, and re-checked after a write above it
/// rather than drawn again.
///
/// Not the synthesized `==`: an `AnyHashable`'s calls `1`, `Int8(1)` and `1.0`
/// equal, which a selection of one of those types matches differently
/// (``ContainerValues/resolveTag(_:includeOptional:as:)`` casts the tag). Every stored field is
/// compared; one added must be added here. Not a public conformance: the type
/// is internal, so no app's own extension can meet it.
extension _TaggedView: Equatable where Content: Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.includeOptional == rhs.includeOptional && lhs.tagValue.isSameValue(as: rhs.tagValue)
            && lhs.content == rhs.content
    }
}

/// A tag is one of the view's container values, as in SwiftUI: what
/// ``ContainerValues/tag(for:)`` and ``ContainerValues/hasTag(_:)`` answer.
@MainActor extension _TaggedView: ContainerValueWriting {
    func writeContainerValues(into values: inout ContainerValues) {
        values.appendTag(tagValue, includeOptional: includeOptional)
    }
}

// MARK: - Tag Modifier

extension View {
    /// Sets a unique tag value to use for selection within an enclosing
    /// container such as a ``Picker`` or a ``List``.
    ///
    /// ```swift
    /// Picker("Speed", selection: $speed) {
    ///     Text("Slow").tag(Speed.slow)
    ///     Text("Fast").tag(Speed.fast)
    /// }
    ///
    /// List(selection: $letter) {
    ///     Text("alpha").tag("a")
    ///     Text("beta").tag("b")
    /// }
    /// ```
    ///
    /// The tag's type must match the container's selection-value type — or be
    /// the type it wraps, which is what `includeOptional` is about. Outside
    /// such a container the modifier has no visible effect: the view renders
    /// exactly as it would untagged.
    ///
    /// ## In a List
    ///
    /// A tag is what makes a *statically-built* row selectable, exactly as in
    /// SwiftUI: a row that carries none falls back to its ordinal, which can be
    /// expressed only when the selection is an `Int`.
    ///
    /// On a row produced by a ``ForEach`` the tag is a *default* the element's
    /// `id` supplies, and writing one explicitly replaces it — SwiftUI's rule,
    /// worked end to end in Apple's own `Picker` documentation, where a row of
    /// `ForEach(Flavor.allCases)` carrying `.tag(flavor.suggestedTopping)`
    /// binds the topping rather than the flavour:
    ///
    /// ```swift
    /// List(selection: $topping) {
    ///     ForEach(Flavor.allCases) { flavor in
    ///         Text(flavor.name).tag(flavor.suggestedTopping)
    ///     }
    /// }
    /// ```
    ///
    /// The tag is the row's SELECTION value and nothing else. The row's
    /// *identity* is still its element's `id` — what its `@State`, its focus
    /// and its cached buffer are keyed by, and the key a
    /// ``ScrollViewProxy/scrollTo(_:anchor:)`` seeks — so a tag changes what
    /// the binding receives and does not make the row a second scroll target.
    /// An untagged loop row is unchanged: its `id` is its selection value.
    ///
    /// This holds wherever a `List` can see the `ForEach`: as the `List`'s
    /// content or a `Section`'s, and flattened in beside hand-written rows or a
    /// second `ForEach` — each looped row answers by its OWN loop's rule, tag
    /// first, whatever the rows beside it are called. (Behind a menu style's
    /// content, which the list cannot see into, it does not.) An untagged
    /// hand-written row beside a loop falls back to its ordinal, and loses
    /// even that (drawing unselectable, as SwiftUI draws every untagged row)
    /// where a looped row already answers to the same number.
    ///
    /// The tag must be the row's OWN wrapper — `Text("a").tag("a")`, not
    /// `Text("a").tag("a").padding()`, which is `.badge(_:)`'s rule as well.
    ///
    /// ## As a container value
    ///
    /// A tag is also one of the view's ``ContainerValues``, which a custom
    /// ``Layout`` reads with ``ContainerValues/tag(for:)`` and
    /// ``ContainerValues/hasTag(_:)``. That reading sees through modifiers that
    /// are not containers, as SwiftUI's does: `Text("a").tag(5).padding()` has
    /// tag 5 there. (`List` and `Picker` still read the row's own wrapper only.)
    ///
    /// ## includeOptional
    ///
    /// A `Picker` bound to `Binding<Speed?>` matches `.tag(Speed.slow)`,
    /// because the tag is cast INTO the selection's type and `as?` promotes a
    /// value to its Optional. That is almost always what you want, and it is
    /// what an unlabelled `.tag(_:)` has always done here, so `true` is the
    /// default and the shipped behaviour.
    ///
    /// `false` withholds the promotion, so the tag matches a `Speed` selection
    /// and not a `Speed?` one. The case for it is a picker over an Optional
    /// where some row is tagged `nil` and the distinction between "no choice"
    /// and a choice has to survive.
    ///
    /// - Parameters:
    ///   - tag: The hashable value to associate with this view.
    ///   - includeOptional: Whether the tag also matches a selection of the
    ///     tag's Optional type.
    /// - Returns: A view tagged with the given value.
    nonisolated public func tag<V: Hashable>(_ tag: V, includeOptional: Bool = true) -> some View {
        _TaggedView(tagValue: AnyHashable(tag), includeOptional: includeOptional, content: self)
    }
}

// MARK: - Reading a tag

// Probe: `Tools/SwiftUIProbes/NavigationLink as a list row/links.out`.
/// A view carrying a `.tag(_:)`, minus its content type.
///
/// The `BadgeCarrying` shape from `BadgeModifier`: a private protocol the
/// generic wrapper conforms to, so a container holding its row as `any View`
/// can ask it. `Picker` has no need of it — it reads each member's
/// ``ContainerValues/tag(for:)`` — but a `List` row arrives already resolved
/// to one child, and asks it here, through the same wrappers
/// (``View/selectionTag(as:)``).
///
/// `.tag(_:)` is one conformer. A `NavigationLink(value:)` is the other: in a
/// list with a selection its value names its row, unless a `.tag(_:)` outside it
/// names another, as SwiftUI's does.
/// Unlike a tag it is no container value, so ``ContainerValues/tag(for:)`` does
/// not see it. `nil` when this instance carries none: a link to a view, or to a
/// `nil` value.
@MainActor
package protocol TagCarrying {
    var carriedTag: (value: AnyHashable, includeOptional: Bool)? { get }
}

@MainActor extension _TaggedView: TagCarrying {
    package var carriedTag: (value: AnyHashable, includeOptional: Bool)? {
        (tagValue, includeOptional)
    }
}

extension View {
    // Until 2026-10-18 only an outermost `.tag(_:)` was read, and such a row fell
    // back on its ordinal or its element's id.
    /// The selection value this view's `.tag(_:)` names — `nil` when it carries no
    /// tag, or one that cannot be expressed as `Value`.
    ///
    /// Read through every single-content wrapper written after the tag, as
    /// ``ContainerValues/tag(for:)`` reads it for a `Picker`: a tag is a container
    /// value, and SwiftUI documents a value as "unaffected by views that aren't
    /// containers", so `Text("a").tag("a").padding()` names "a". The outermost
    /// `.tag(_:)` wins where there are several, as the outermost write of a
    /// container value does.
    ///
    /// Gated by the static witness ``View/_providesContainerValues``, a
    /// compile-time constant chain: a row type with no tag inside it answers
    /// without a cast, and the walk is a cast per wrapper only for a row that
    /// carries a container value.
    ///
    /// Used by `List` to key a row: a statically-built one, where the fallback is
    /// the row's ordinal, and a `ForEach` row, where it is the element's own `id`.
    func selectionTag<Value: Hashable>(as valueType: Value.Type) -> Value? {
        guard Self._providesContainerValues else { return nil }
        var current: any View = self
        while type(of: current)._providesContainerValues {
            if let tag = (current as? any TagCarrying)?.carriedTag {
                return ContainerValues.resolveTag(tag.value, includeOptional: tag.includeOptional, as: valueType)
            }
            guard let wrapper = current as? any SingleContentWrapper else { return nil }
            current = wrapper.wrappedContent
        }
        return nil
    }

    /// ``View/selectionTag(as:)`` for a row a child walk holds, seeing past
    /// `ForEach`'s value memo — `ListRowBadge.extract(fromRow:)`'s shape, for the same
    /// wrapper.
    ///
    /// A looped row of an `Equatable` element reaches a flattening walk wrapped in
    /// `_MemoizedRow`, which is `Renderable` and so opaque to the plain cast: its
    /// tag was simply not there. `FlattenedRowIDs` asks the row's loop instead
    /// wherever it can place the row, and asks this for a looped row it could not.
    ///
    /// The memo's TYPE is asked before its content, and only a row type carrying
    /// a `.tag(_:)` is built — ``_ValueMemoWrapping/memoizedContent`` BUILDS the
    /// row, and the memo exists so that most rows are not.
    func rowSelectionTag<Value: Hashable>(as valueType: Value.Type) -> Value? {
        if let tag = selectionTag(as: valueType) { return tag }
        guard let memo = self as? any _ValueMemoWrapping,
            memo.memoizedContentType.carriesTag
        else { return nil }
        return memo.memoizedContent.selectionTag(as: valueType)
    }

    /// Whether ``View/selectionTag(as:)`` could ever answer for a view of
    /// this type — a static property of the row TYPE, no instance needed.
    ///
    /// ``View/carriesBadge``'s gate, for the same reason it exists: a
    /// `ForEach` row's tag can only be read off the BUILT row, and a `List` asks
    /// for a row's id on every frame, for the whole visible window. A row type
    /// that cannot be carrying a tag — one with no container value anywhere
    /// inside its wrappers (``View/_providesContainerValues``, a compile-time
    /// constant) — skips that build and keeps the key-path read it had.
    static var carriesTag: Bool {
        _providesContainerValues
    }
}

extension ContainerValues {
    /// Resolves a type-erased tag against a container's selection-value type.
    ///
    /// Cast the TAG into the selection's type; never compare two `AnyHashable`s.
    /// `as?` promotes a value to its Optional as a language rule, so
    /// `.tag(Speed.slow)` matches a `Speed?` selection on every platform.
    /// (`AnyHashable` equality does the same thing only for types carrying an ObjC
    /// bridge, which is how `TabView` came to draw the wrong tab on Linux-shaped
    /// input — see its `index(matching:)`.)
    ///
    /// `includeOptional: false` withholds exactly that promotion, by requiring the
    /// tag's DYNAMIC type to be the selection type rather than something
    /// assignable to it.
    ///
    /// One function rather than one rule per container: `Picker` and `List` both
    /// match tags, and the comment above is the whole of why the obvious
    /// alternative is wrong.
    package static func resolveTag<Value: Hashable>(
        _ tag: AnyHashable, includeOptional: Bool, as valueType: Value.Type
    ) -> Value? {
        guard includeOptional || type(of: tag.base) == Value.self else { return nil }
        return tag.base as? Value
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. Read-only: it does
/// NOT conform to ``ContentRewrapping``, so nothing about it is distributed to
/// the members of multi-view content.
@MainActor extension _TaggedView: SingleContentWrapper {
    var wrappedContent: Content { content }
}

/// A tag on several views tags each of them, as SwiftUI's modifier on a
/// `Group` reaches each member: `Group { Text("a"); Text("b") }.tag(1)` in a
/// `List` is two rows tagged `1`, and in an `HStack` two children side by
/// side, not one column of two.
@MainActor extension _TaggedView: ContentRewrapping {
    func rewrapping<V: View>(_ view: V) -> any View {
        _TaggedView<V>(tagValue: tagValue, includeOptional: includeOptional, content: view)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``ContentRewrapping`` wrapper — each member comes back tagged.
@MainActor extension _TaggedView: ChildViewProvider where Content: ChildViewProvider {}

/// Each of a row's cells tagged, as each member is.
@MainActor extension _TaggedView: GridRowProviding where Content: GridRowProviding {}

/// A tag written on a form row tags the row the form lays out, which keeps its
/// place: SwiftUI's form keeps a tagged row in it (measured).
@MainActor extension _TaggedView: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        _TaggedView<V>(tagValue: tagValue, includeOptional: includeOptional, content: row)
    }
}
