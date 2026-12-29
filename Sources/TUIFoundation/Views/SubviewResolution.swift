//  🖥️ TUI — A Terminal UI framework for Swift
//  SubviewResolution.swift
//
//  How a view is taken apart into the members `Group(subviews:)`,
//  `ForEach(subviews:)` and the section APIs hand out.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Members

/// The members of a view, resolved in one scope and pinned there.
///
/// Backed lazily for the shape that matters at scale — a lone `ForEach`, whose
/// count and ids come straight from its data without building a row — and by
/// an array otherwise. Shared by a collection and every slice and proxy taken
/// from it, so a member resolves to the same identity however it is reached.
@MainActor
struct SubviewMembers {
    private enum Storage {
        /// Resolved members, each with where its implicit tag comes from.
        case eager([Member])
        /// A lone loop's rows, built and pinned per subscript.
        case lazy(ChildViewCollection, scope: ViewIdentity)
    }

    /// One resolved member.
    @MainActor
    struct Member {
        /// The member, its identity pinned.
        let child: ChildView
        /// The row ids of the container it was resolved from, when any of its
        /// siblings was a `ForEach` row — asked for its implicit tag only.
        let rowIDs: FlattenedRowIDs<AnyHashable>?
        /// Its index among that container's resolved children.
        let rowIndex: Int

        /// The element id this member is tagged with by default, if it is a
        /// `ForEach` row.
        var implicitTag: AnyHashable? { rowIDs?.elementID(ofChildAt: rowIndex) }
    }

    private let storage: Storage

    /// How many members there are. Never builds a row.
    let count: Int

    /// No members.
    static let empty = Self(storage: .eager([]))

    private init(storage: Storage) {
        self.storage = storage
        switch storage {
        case .eager(let members): count = members.count
        case .lazy(let collection, _): count = collection.count
        }
    }

    /// Already-resolved members.
    init(_ members: [Member]) {
        self.init(storage: .eager(members))
    }

    /// The members of `base`, resolved under `scope` and pinned there.
    ///
    /// A `Section` among them is flattened into its header's, content's and
    /// footer's members (SwiftUI counts `Section { a; b } header: { h }
    /// footer: { f }` as four), an `EmptyView` contributes none, and every
    /// other child is one member — including a container, whose own children
    /// stay inside it.
    init(resolving base: some View, in scope: RenderContext) {
        if let loop = base as? any SubviewsLoop, loop.membersResolveLazily {
            self.init(
                storage: .lazy(
                    ChildViewCollection.resolve(from: base, context: scope), scope: scope.identity))
            return
        }
        var members: [Member] = []
        Self.appendMembers(of: base, in: scope, flatteningSections: true, into: &members)
        self.init(storage: .eager(members))
    }

    /// The member at `index`, pinned.
    func child(at index: Int) -> ChildView {
        switch storage {
        case .eager(let members): members[index].child
        case .lazy(let collection, let scope): collection[index].pinningIdentity(to: scope)
        }
    }

    /// The element id the member at `index` is tagged with by default.
    func implicitTag(at index: Int) -> AnyHashable? {
        switch storage {
        case .eager(let members): members[index].implicitTag
        case .lazy(let collection, _): collection.anyID(at: index)
        }
    }

    /// The members in `range`, as a container's child collection: lazily for a
    /// lone loop's rows, so a lazy stack placed around them still builds only
    /// the rows it draws.
    func childViewCollection(_ range: Range<Int>) -> ChildViewCollection {
        switch storage {
        case .eager(let members):
            return ChildViewCollection(eager: members[range].map(\.child))
        case .lazy(let collection, let scope):
            let lower = range.lowerBound
            return ChildViewCollection(
                count: range.count,
                key: { collection.key(at: lower + $0) ?? "" },
                anyID: { collection.anyID(at: lower + $0) },
                build: { collection[lower + $0].pinningIdentity(to: scope) })
        }
    }

    /// The members in `range`, built.
    func children(_ range: Range<Int>) -> [ChildView] {
        range.map(child(at:))
    }
}

// Decisions B15.
/// A provider whose children can be handed out lazily as members — a
/// `ForEach`, whose lazy collection is its members already (one per row, or
/// each of the views of a row of several), unless its rows are
/// sections, which the walk below takes apart itself.
@MainActor
protocol SubviewsLoop {
    /// Whether the loop's lazy children are its members — a static property
    /// of the row type, so no row is built to answer it.
    var membersResolveLazily: Bool { get }
}

@MainActor extension ForEach: SubviewsLoop where Content: View {
    var membersResolveLazily: Bool {
        !Content.isSectionType
    }
}

// MARK: - The Walk

extension SubviewMembers {
    /// Appends the members `base` resolves to under `scope`, pinned there.
    ///
    /// - Parameters:
    ///   - flatteningSections: Whether a `Section` among them becomes its parts'
    ///     members. The section APIs keep the top level's sections whole and
    ///     flatten only those nested inside a section's content.
    ///   - takingRowsApart: Whether a `ForEach` row that is one child to a
    ///     container that draws it is the views it holds here
    ///     (``ChildView/viewsOfRow(in:)``).
    static func appendMembers(
        of base: some View, in scope: RenderContext, flatteningSections: Bool, takingRowsApart: Bool = false,
        into members: inout [SubviewMembers.Member]
    ) {
        // Sections whole (`RenderContext.keepsSectionsWhole`), so this walk takes
        // them apart itself — or, for the section APIs, keeps them — rather than
        // the splice handing over their parts unlabelled.
        let whole = scope.keepingSectionsWhole()
        let children = resolveChildViews(from: base, context: whole)
        // Only a `ForEach` makes a keyed child, so a container of hand-written
        // views has no implicit tags to place.
        let rowIDs =
            children.contains { $0.identityChildKey != nil }
            ? FlattenedRowIDs<AnyHashable>(content: base, children: children, sectionsWhole: true) : nil
        func append(_ child: ChildView, at index: Int) {
            if child.isEmptyMember { return }
            if takingRowsApart, let views = child.viewsOfRow(in: whole) {
                for view in views { append(view, at: index) }
                return
            }
            if flatteningSections, let section = SectionParts.parts(of: child) {
                let sectionScope = child.pinnedScope(in: scope)
                for part in section.scopedParts(in: sectionScope) {
                    appendMembers(
                        of: part.view, in: part.scope, flatteningSections: true, takingRowsApart: takingRowsApart,
                        into: &members)
                }
                return
            }
            members.append(
                Member(
                    child: child.pinningIdentity(to: scope.identity), rowIDs: rowIDs, rowIndex: index))
        }
        for (index, child) in children.enumerated() { append(child, at: index) }
    }
}

extension ChildView {
    // The rows kept whole: decisions D1S, B-D1S-3 and B-D1S-5 (`View.typeRowMemberCount`).
    /// The views this child holds, where it is a `ForEach` row that chooses what it
    /// is — an `if`, an `if`/`else`, a `switch` — or erases it in an `AnyView`, and
    /// `nil` where it is anything else.
    ///
    /// A loop hands such a row over whole, as one child, so that a lazy stack or a
    /// `List` need not build every row to count them: drawn, it is what it holds.
    /// Read, it is nothing: a dialog's button, a picker's option and its tag are
    /// what is IN the row, and were not found. A container that reads its content
    /// builds every row anyway, so for it the row is its views, as SwiftUI counts
    /// them — none for an `if` that holds nothing.
    ///
    /// Each at the identity it has drawn in the row, and keyed by the row's
    /// element, as the views of a row a loop takes apart itself are
    /// (`ForEach.rowMembers(of:context:)`).
    fileprivate func viewsOfRow(in scope: RenderContext) -> [ChildView]? {
        guard let key = identityChildKey else { return nil }
        let view = wrappedView
        let memo = view as? any _ValueMemoWrapping
        let rowType: any View.Type = memo?.memoizedContentType ?? type(of: view)
        guard rowType.rowTypeHoldsViews else { return nil }
        let rowScope = renderContext(under: scope)
        func views<Row: View>(of row: Row) -> [ChildView] {
            resolveChildViews(from: row, context: rowScope).map {
                $0.pinningIdentity(to: rowScope.identity).keyedAsMember(ofRowKeyed: key)
            }
        }
        guard let memo else {
            let held = views(of: view)
            // One the resolution keeps whole after all, an `AnyView` round one view.
            return held.count == 1 && type(of: held[0].wrappedView) == type(of: view) ? nil : held
        }
        // Built here rather than by the memo as it draws, so what the loop's
        // closure reads is observed here.
        let row = RenderObservation.observingBodyClosure(of: type(of: view), context: rowScope, observesWhenMeasuring: true) {
            memo.memoizedContent
        }
        return views(of: row)
    }
}

extension View {
    /// Whether a row of this type is taken apart by ``ChildView/viewsOfRow(in:)``: a provider
    /// of children, or a view of the app's own that hands over its body's. Not a
    /// section, which the walk takes apart, or keeps, itself.
    fileprivate static var rowTypeHoldsViews: Bool {
        (self is any ChildViewProvider.Type || isTakenApartAsComposite) && !isSectionType
    }
}

extension ChildView {
    /// `scope` moved to the identity this child pins to in it — where a section's
    /// parts resolve.
    func pinnedScope(in scope: RenderContext) -> RenderContext {
        var pinned = scope
        pinned.identity = pinningIdentity(to: scope.identity).pinnedIdentity ?? scope.identity
        return pinned
    }

    /// Whether this child is an `EmptyView`, which SwiftUI does not count as a
    /// subview — `if false { … }` contributes nothing either, but that is already
    /// gone by the time a child exists.
    var isEmptyMember: Bool {
        wrappedView.throughWrappers(as: EmptyView.self) != nil
    }
}

// MARK: - Sections as Members

/// A section's three parts, each a view, and the actions
/// `.sectionActions(content:)` gave it, with the modifiers written on the
/// section put back round each part — how a modifier written on a section
/// reaches its parts, as one written on a `Group` reaches its members.
@MainActor
package struct SectionParts {
    /// A modifier written on the section, putting a copy of itself back round
    /// a part, in the scope the section's parts resolve in — where an effect
    /// written once is keyed (``OnceAcrossMembers``).
    package typealias PutBack = @MainActor (any View, RenderContext) -> any View

    private let header: any View
    private let content: any View
    private let footer: any View

    /// Whether the section has a header: an `EmptyView` one is none, whatever
    /// is written on the section. (Asked of the header once a modifier was
    /// round it, it answered that a section under `.padding()` had one, and a
    /// menu drew it as an empty line.)
    package let hasHeader: Bool

    /// The modifiers written on the section, innermost first.
    private var putBacks: [PutBack] = []

    /// The actions, and how many of ``putBacks`` were written inside them —
    /// those do not reach them; the ones written over them do.
    private var writtenActions: (view: any View, inside: Int)?

    init(header: any View, content: any View, footer: any View) {
        self.header = header
        self.content = content
        self.footer = footer
        self.hasHeader = !(header is EmptyView)
    }

    /// These parts with `putBack` written round them, and round the actions,
    /// which it is written over too.
    package func putting(_ putBack: @escaping PutBack) -> Self {
        var parts = self
        parts.putBacks.append(putBack)
        return parts
    }

    /// Gives the section `actions`, under the modifiers written on it from
    /// here on.
    package mutating func setActions(_ actions: any View) {
        writtenActions = (actions, putBacks.count)
    }

    /// The actions `.sectionActions(content:)` gave the section, with the
    /// modifiers written over them round them, in the section's scope.
    package func actions(in section: RenderContext) -> (any View)? {
        guard let writtenActions else { return nil }
        return putBacks[writtenActions.inside...].reduce(writtenActions.view) { $1($0, section) }
    }

    /// Each part, with the modifiers written on the section round it, and the
    /// scope its members resolve in: a step of its own under the section, so a
    /// header's `Text` and a content `Text` never share an identity.
    func scopedParts(in section: RenderContext) -> [(view: any View, scope: RenderContext)] {
        [header, content, footer].enumerated().map { index, part in
            let view = putBacks.reduce(part) { $1($0, section) }
            return (view, section.withChildIdentity(erasedType: type(of: view), index: index))
        }
    }
}

/// A `Section`: its parts as written. A section under modifiers is one too,
/// read through them (``View/isSectionType``).
@MainActor
package protocol SectionPartsProviding {
    /// The section's header, content and footer.
    var sectionParts: SectionParts { get }
}

@MainActor extension Section: SectionPartsProviding where Parent: View, Content: View, Footer: View {
    package var sectionParts: SectionParts {
        SectionParts(header: header, content: content, footer: footer)
    }
}

extension SectionParts {
    // SEARCH-MENU-PERF.
    /// The parts of `child` if it is a section, through any modifiers on it
    /// (``SectionParts/parts(ofView:)``) — and through `ForEach`'s row memo, whose TYPE
    /// is asked first so only a section row is built.
    ///
    /// The child's type is asked first of all (``View/typeMayBeSection``, kept per
    /// type), so a child that is no section costs a table read, not the casts: a
    /// menu asks it of every item on every frame, and on a menu of 500 items the
    /// casts were 5.9% of a frame of walking it.
    package static func parts(of child: ChildView) -> SectionParts? {
        let view = child.wrappedView
        guard view.typeMayBeSection else { return nil }
        if let parts = parts(ofView: view) { return parts }
        guard child.identityChildKey != nil, let memo = view as? any _ValueMemoWrapping,
            memo.memoizedContentType.isSectionType
        else { return nil }
        return parts(ofView: memo.memoizedContent)
    }
}

extension ChildView {
    /// This child as the section a `List` reads, if it is one — through any
    /// modifiers on it (``View/sectionRows``) and `ForEach`'s row memo, as
    /// ``SectionParts/parts(of:)`` reads it.
    package var sectionRows: (any SectionRowExtractor)? {
        let view = wrappedView
        guard view.typeMayBeSection else { return nil }
        if let section = view.sectionRows { return section }
        guard let memo = view as? any _ValueMemoWrapping, memo.memoizedContentType.isSectionType
        else { return nil }
        return memo.memoizedContent.sectionRows
    }
}

extension View {
    /// Whether a child of this view's type may be a section — what
    /// ``SectionParts/parts(of:)`` finds — answered once per type and kept
    /// (`BodyWitnessMemo.sectionParts`): a section's type, under any modifiers
    /// (``View/isSectionType``), or `ForEach`'s value memo round a row of such a
    /// type. Both are facts about the type: the memo's
    /// ``_ValueMemoWrapping/memoizedContentType`` is its `Content`, whatever the
    /// instance. `false` means `SectionParts.parts(of:)` answers `nil` for any child of
    /// this type.
    var typeMayBeSection: Bool {
        unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.sectionParts, for: Self.self) {
            if Self.isSectionType { return true }
            guard let memo = self as? any _ValueMemoWrapping else { return false }
            return memo.memoizedContentType.isSectionType
        }
    }
}
