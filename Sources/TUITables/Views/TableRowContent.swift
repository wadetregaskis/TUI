//  🖥️ TUI — A Terminal UI framework for Swift
//  TableRowContent.swift
//
//  The protocol a table's rows are written in, the content types that compose
//  rows, and the walk that flattens them for the renderer.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - TableRowContent

/// A description of one or more of a table's rows.
///
/// Like a ``View``, a `TableRowContent` describes rows by composing other row
/// content. The simplest row is a ``TableRow``; ``ForEach`` builds rows from a
/// collection, and ``TableRowBuilder`` composes several, with an `if` and
/// `Group` among them:
///
/// ```swift
/// Table(of: Person.self) {
///     TableColumn("Name", value: \.name)
/// } rows: {
///     TableRow(Person(givenName: "Juan", familyName: "Chavez"))
///     ForEach(people) { person in
///         TableRow(person)
///     }
/// }
/// ```
///
/// Row content factored into a property or a type of its own is written the
/// way SwiftUI's is: a ``tableRowBody`` built with
/// `@TableRowBuilder<Value>`.
@preconcurrency @MainActor
public protocol TableRowContent<TableRowValue>: _TableRowValued {
    /// The type of value each of these rows stands for.
    associatedtype TableRowValue = TableRowBody.TableRowValue

    /// The type of ``tableRowBody``.
    associatedtype TableRowBody: TableRowContent

    /// The rows this content is made of, listed with `@TableRowBuilder`.
    var tableRowBody: TableRowBody { get }

    /// Appends `content`'s rows to `rows`, in order.
    ///
    /// Not to be implemented by hand. Every row type the framework defines
    /// implements it, and the default — for content an app writes — finds the
    /// rows of ``tableRowBody``.
    ///
    /// A static requirement rather than a cast to an internal protocol, for
    /// the reason ``TableColumnContent/_appendColumns(_:to:)`` is one: that
    /// cast was to `any P<Content.TableRowValue>`, whose metadata the runtime
    /// looked up by mangled name on every call — and a `ForEach` of rows made
    /// it once per ROW, on every body evaluation.
    static func _appendRows(_ content: Self, to rows: inout _TableRowList<TableRowValue>)
}

// MARK: - Flattening

/// A table's rows, in order, for the renderer: each a value, with the rows
/// beneath it when it is a branch of a hierarchical table.
///
/// You don't use this type directly: it is what
/// ``TableRowContent/_appendRows(_:to:)`` appends to.
public struct _TableRowList<Value: Identifiable> {
    /// The rows' values, in order: the whole table, when it is not a tree.
    private(set) var values: [Value] = []

    /// The rows as nodes, once one of them has needed to be more than its
    /// value — a branch, or a row a row modifier reached — and `nil` until
    /// then, with ``values`` as the whole of the list.
    ///
    /// A flat list of plain rows, which a `ForEach` of `TableRow`s makes, is
    /// nearly every list, and a node per row — built, then mapped back to its
    /// value for the table — was about a third of the body evaluation of such
    /// a table. When it is set it has one node per value, in order.
    private var builtNodes: [_TableRowNode<Value>]?

    /// Flat per-row traits when `hasTraits && !isTree`, avoiding `_TableRowNode`
    /// allocation for flat modified tables.
    private var flatTraits: [_TableRowTraits]?

    /// The rows, in order.
    var nodes: [_TableRowNode<Value>] {
        if let builtNodes { return builtNodes }
        if let flatTraits {
            return zip(values, flatTraits).map { value, traits in
                _TableRowNode(value: value, children: nil, isExpanded: nil, traits: traits)
            }
        }
        return values.map { _TableRowNode(value: $0, children: nil, isExpanded: nil) }
    }

    /// Whether any row has rows beneath it — only then is the table an outline.
    private(set) var isTree = false

    /// Whether a row modifier reached any of these rows — only then does the
    /// table read their traits at all.
    private(set) var hasTraits = false

    /// The loops among these rows that take payloads in between their rows,
    /// each with the rows it drew.
    private(set) var insertions: [_TableRowInsertion] = []

    /// How many of these rows the elements of the loop that made them had
    /// made by the end of each, where they are one loop's rows and some
    /// element made other than one row; `nil` for any other list, the usual
    /// loop of a row an element among them. What a loop's insertion turns a
    /// row into an element by (``_TableRowInsertion/elementEnds``).
    ///
    /// Good only while its last count is the number of rows here: rows
    /// appended after the loop's are no element's.
    private var loopElementEnds: [Int]?

    /// The number of rows.
    var count: Int { values.count }

    /// Notes what the loop that made these rows, into a list that held none,
    /// found of its elements' rows (``loopElementEnds``): `nil` where each
    /// made one. Always noted, so that a loop inside the first element, which
    /// notes its own, never answers for the loop around it.
    mutating func noteLoopElements(ends: [Int]?) {
        loopElementEnds = ends
    }

    /// The section headers among these rows, each at the row it is drawn
    /// above — the count of rows before it, so one after the last row is
    /// drawn below them all.
    private(set) var sectionHeaders: [_TableSectionHeader] = []

    /// Appends a section's header row: a view across the table, drawn above
    /// whatever row is appended next.
    mutating func appendSectionHeader(_ view: AnyView) {
        sectionHeaders.append(_TableSectionHeader(view: view, beforeRow: values.count))
    }

    /// The rows' traits, in order, or `nil` when no row modifier reached them.
    var traits: [_TableRowTraits]? {
        guard hasTraits else { return nil }
        if let flatTraits { return flatTraits }
        return nodes.map { $0.traits }
    }

    /// Appends a row with nothing beneath it.
    mutating func append(_ value: Value) {
        values.append(value)
        builtNodes?.append(_TableRowNode(value: value, children: nil, isExpanded: nil))
        flatTraits?.append(_TableRowTraits())
    }

    /// Appends rows with nothing beneath them.
    mutating func append<S: Sequence>(contentsOf newValues: S) where S.Element == Value {
        let start = values.endIndex
        values += newValues
        builtNodes? += values[start...].lazy.map { _TableRowNode(value: $0, children: nil, isExpanded: nil) }
        if flatTraits != nil {
            flatTraits? += repeatElement(_TableRowTraits(), count: values.count - start)
        }
    }

    /// Appends a row of a tree — a branch, or a leaf beside one — which makes
    /// the table an outline.
    mutating func append(treeNode node: _TableRowNode<Value>) {
        isTree = true
        buildNodes()
        values.append(node.value)
        builtNodes?.append(node)
    }

    /// Appends another list's rows, and its loops' insertions at the rows
    /// they land on here.
    mutating func append(contentsOf other: _TableRowList<Value>) {
        // Into an empty list — content an app writes, its body's rows handed
        // to the fresh list of the branch it opens — the other list is the
        // result as it stands: taken, its arrays shared, not copied row by row.
        if values.isEmpty, builtNodes == nil, flatTraits == nil, insertions.isEmpty, sectionHeaders.isEmpty, !isTree,
            !hasTraits
        {
            self = other
            return
        }
        isTree = isTree || other.isTree
        hasTraits = hasTraits || other.hasTraits
        let base = values.count
        insertions += other.insertions.map { insertion in
            var moved = insertion
            moved.rows = (insertion.rows.lowerBound + base)..<(insertion.rows.upperBound + base)
            return moved
        }
        sectionHeaders += other.sectionHeaders.map { header in
            var moved = header
            moved.beforeRow += base
            return moved
        }
        if builtNodes != nil || other.builtNodes != nil {
            buildNodes()
            builtNodes? += other.nodes
        } else if flatTraits != nil || other.flatTraits != nil {
            if flatTraits == nil { flatTraits = Array(repeating: _TableRowTraits(), count: base) }
            if let otherTraits = other.flatTraits {
                flatTraits? += otherTraits
            } else {
                flatTraits? += repeatElement(_TableRowTraits(), count: other.values.count)
            }
        }
        values += other.values
    }

    /// These rows as a branch of a tree, or a tree's roots: the rows, and the
    /// loops among them that take payloads in between their rows.
    ///
    /// Where no row is more than its value, the branch keeps the values
    /// (``_TableRowBranch/leaves``) rather than a node made for each. Rows a
    /// row modifier reached are more than their values, tree or not: their
    /// traits go with them, as nodes.
    var branch: _TableRowBranch<Value> {
        if builtNodes == nil, flatTraits == nil {
            return _TableRowBranch(leaves: values, insertions: insertions)
        }
        return _TableRowBranch(nodes: nodes, insertions: insertions)
    }

    /// Makes every row here one loop that takes payloads in between its rows.
    mutating func addInsertion(accepts: @escaping (Any) -> Bool, perform: @escaping (Int, [Any]) -> Void) {
        insertions.append(
            _TableRowInsertion(
                rows: 0..<values.count, accepts: accepts, perform: perform,
                elementEnds: loopElementEnds?.last == values.count ? loopElementEnds : nil))
    }

    /// Applies a row modifier to every row here, and to every row beneath
    /// them whenever those are built.
    @MainActor
    mutating func modifyTraits(_ apply: @escaping (inout _TableRowTraits) -> Void) {
        hasTraits = true
        if let nodes = builtNodes {
            builtNodes = nodes.map { $0.applying(apply) }
        } else {
            var traits = flatTraits ?? Array(repeating: _TableRowTraits(), count: values.count)
            for index in traits.indices { apply(&traits[index]) }
            flatTraits = traits
        }
    }

    /// Gives every row its node, from here on.
    private mutating func buildNodes() {
        if builtNodes == nil {
            builtNodes = nodes
            flatTraits = nil
        }
    }
}

/// The rows beneath a branch of a hierarchical table — or a tree's roots — and
/// the loops among them that take payloads in between their rows, counted in
/// these rows' own numbering (``_TableRowList/insertions``).
struct _TableRowBranch<Value: Identifiable> {
    /// The rows, unless they are ``leaves``.
    private var builtNodes: [_TableRowNode<Value>]

    /// Every row's value, when every row is a plain leaf — nothing beneath
    /// it, no traits — as most of a tree's branches are: a folder of files.
    /// `nil` otherwise.
    ///
    /// The values, not a node made for each: in this unspecialised code each
    /// node was made through a closure, its metadata looked up at run time,
    /// and then pushed and popped on the flattening's stack, for every leaf of
    /// every open branch on every pass. The flattening lists these whole.
    private(set) var leaves: [Value]?

    var insertions: [_TableRowInsertion] = []
    /// A tree's roots as the collection they came from, in place of
    /// ``nodes`` — `Table(_:children:)`'s, whose outline is kept from pass to
    /// pass (``_TableOutlineCache``).
    var roots: _TableOutlineRoots<Value>?

    init(
        nodes: [_TableRowNode<Value>], insertions: [_TableRowInsertion] = [],
        roots: _TableOutlineRoots<Value>? = nil
    ) {
        self.builtNodes = nodes
        self.insertions = insertions
        self.roots = roots
    }

    /// Plain leaves, `values`.
    init(leaves values: [Value], insertions: [_TableRowInsertion]) {
        self.builtNodes = []
        self.leaves = values
        self.insertions = insertions
    }

    /// The rows, in order: a node for each of the ``leaves``, where it is
    /// they. Set, they are the rows from then on.
    var nodes: [_TableRowNode<Value>] {
        get { leaves?.map { _TableRowNode(value: $0, children: nil, isExpanded: nil) } ?? builtNodes }
        set {
            builtNodes = newValue
            leaves = nil
        }
    }
}

/// One row of a table, and — when it is a branch of a hierarchical table — how
/// to reach the rows beneath it.
struct _TableRowNode<Value: Identifiable> {
    /// The row's value.
    let value: Value

    /// The rows beneath this one, built only when the branch is opened — a
    /// closed folder's contents are never walked. `nil` for a leaf; an empty
    /// result is a branch with nothing in it, which still draws a triangle,
    /// as in SwiftUI.
    ///
    /// Main-actor isolated because building rows is: a `DisclosureTableRow`'s
    /// children come from its row builder, with the loops among them.
    private(set) var children: (@MainActor () -> _TableRowBranch<Value>)?

    /// The expansion a `DisclosureTableRow` was handed, or `nil` for one the
    /// table keeps itself.
    let isExpanded: Binding<Bool>?

    /// What the row modifiers around this row said about it.
    private(set) var traits = _TableRowTraits()

    /// This row with a row modifier applied — to it, and to the rows beneath
    /// it as they are built, since a modifier on a branch's content reaches
    /// every row that content makes.
    @MainActor
    func applying(_ apply: @escaping (inout _TableRowTraits) -> Void) -> Self {
        var node = self
        apply(&node.traits)
        if let children {
            node.children = {
                var branch = children()
                branch.nodes = branch.nodes.map { $0.applying(apply) }
                return branch
            }
        }
        return node
    }
}

extension TableRowContent {
    /// Appends the rows of `content`'s body: what content an app writes
    /// declares. Every row type the framework defines appends its own.
    ///
    /// Checked rather than assumed to be of the same row type, as the
    /// columns' default is: content whose body names another row type
    /// contributes nothing (and trips an assertion in a debug build).
    public static func _appendRows(_ content: Self, to rows: inout _TableRowList<TableRowValue>) {
        let body = tableRows(of: content.tableRowBody)
        guard let typed = body as? _TableRowList<TableRowValue> else {
            assertionFailure("\(Self.self)'s tableRowBody has rows of another type than its TableRowValue")
            return
        }
        rows.append(contentsOf: typed)
    }
}

/// The rows `content` declares, in order, flattened for the renderer.
@MainActor
func tableRows<Content: TableRowContent>(of content: Content) -> _TableRowList<Content.TableRowValue> {
    var rows = _TableRowList<Content.TableRowValue>()
    Content._appendRows(content, to: &rows)
    return rows
}

/// Appends `content`'s rows to `rows`.
@MainActor
func appendTableRows<Content: TableRowContent>(
    _ content: Content, to rows: inout _TableRowList<Content.TableRowValue>
) {
    Content._appendRows(content, to: &rows)
}

// MARK: - TableRow

/// One row of a table, standing for one value.
///
/// Create a row from a value when building a table's rows with the
/// `rows:` closure of a ``Table`` initializer:
///
/// ```swift
/// Table(of: Purchase.self) {
///     TableColumn("Item", value: \.item)
/// } rows: {
///     TableRow(Purchase(item: "Coffee", price: 2.5))
///     ForEach(purchases) { TableRow($0) }
/// }
/// ```
public struct TableRow<Value: Identifiable>: TableRowContent {
    public typealias TableRowValue = Value
    public typealias TableRowBody = Never

    /// The value the row represents.
    let value: Value

    /// Makes the row for `value`.
    ///
    /// The table's columns build the row's cells from it.
    ///
    /// - Parameter value: What the row stands for.
    public init(_ value: Value) {
        self.value = value
    }

    /// Never called: a row hands itself to the table directly.
    public var tableRowBody: Never { fatalError("TableRow is primitive table row content") }
}

extension TableRow {
    /// Appends this row: a row hands itself to the table directly.
    public static func _appendRows(_ content: Self, to rows: inout _TableRowList<Value>) {
        rows.append(content.value)
    }
}

// MARK: - TupleTableRowContent

/// Several pieces of row content, listed one after another in a row closure.
///
/// You don't use this type directly: ``TableRowBuilder`` builds it from the
/// statements of a row closure.
public struct TupleTableRowContent<Value: Identifiable, T>: TableRowContent {
    public typealias TableRowValue = Value
    public typealias TableRowBody = Never

    /// The tuple of row content.
    public var value: T

    /// Appends the tuple's rows in order, built where the elements' types are
    /// still known.
    let appendElements: (inout _TableRowList<Value>) -> Void

    init(_ value: T, appendRows: @escaping (inout _TableRowList<Value>) -> Void) {
        self.value = value
        self.appendElements = appendRows
    }

    /// Never called: a tuple hands its rows to the table directly.
    public var tableRowBody: Never { fatalError("TupleTableRowContent renders its rows directly") }
}

extension TupleTableRowContent {
    /// Appends the tuple's rows, in order.
    public static func _appendRows(_ content: Self, to rows: inout _TableRowList<Value>) {
        content.appendElements(&rows)
    }
}

// MARK: - EmptyTableRowContent

/// Row content with no rows in it.
///
/// You don't use this type directly: it stands for the header or footer a
/// row ``Section`` was not given.
public struct EmptyTableRowContent<Value: Identifiable>: TableRowContent {
    public typealias TableRowValue = Value
    public typealias TableRowBody = Never

    init() {}

    /// Never called: there are no rows to describe.
    public var tableRowBody: Never { fatalError("EmptyTableRowContent has no rows") }
}

extension EmptyTableRowContent {
    /// Appends nothing.
    public static func _appendRows(_ content: Self, to rows: inout _TableRowList<Value>) {}
}

// MARK: - TableForEachContent

/// The rows a table makes from a collection: a ``TableRow`` for each element.
///
/// You don't use this type directly: the ``Table`` initializers that take a
/// collection build their rows with it.
public struct TableForEachContent<Data: RandomAccessCollection>: TableRowContent
where Data.Element: Identifiable {
    public typealias TableRowValue = Data.Element

    /// The rows' data.
    let data: Data

    init(_ data: Data) {
        self.data = data
    }

    /// The type of the rows: one ``TableRow`` per element.
    ///
    /// Spelled out where SwiftUI's is opaque: SwiftUI declares the alias, and an
    /// opaque body here would declare none.
    public typealias TableRowBody = ForEach<Data, Data.Element.ID, TableRow<Data.Element>>

    /// The rows: one ``TableRow`` per element.
    public var tableRowBody: TableRowBody {
        ForEach(data)
    }
}

extension TableForEachContent {
    /// Appends a row for each element of the data.
    public static func _appendRows(_ content: Self, to rows: inout _TableRowList<Data.Element>) {
        rows.append(contentsOf: content.data)
    }
}

// MARK: - Never

extension Never: TableRowContent {
    public typealias TableRowBody = Never

    /// Never called: `Never` is the body type of primitive row content.
    public var tableRowBody: Never { fatalError("Never has no table row body") }
}

// MARK: - Optional

extension Optional: TableRowContent where Wrapped: TableRowContent {
    public typealias TableRowBody = Never

    /// Never called: an optional hands its rows to the table directly.
    public var tableRowBody: Never { fatalError("Optional renders its rows directly") }
}

extension Optional where Wrapped: TableRowContent {
    /// Appends the wrapped content's rows, or none.
    @MainActor
    public static func _appendRows(_ content: Self, to rows: inout _TableRowList<Wrapped.TableRowValue>) {
        guard let content else { return }
        appendTableRows(content, to: &rows)
    }
}

// MARK: - Group

extension Group: TableRowContent where Content: TableRowContent {
    public typealias TableRowBody = Never

    /// Never called: a group hands its rows to the table directly.
    public var tableRowBody: Never { fatalError("Group renders its rows directly") }

    /// Gathers several rows into one piece of row content.
    ///
    /// - Parameter content: The rows, listed one after another.
    public init<R>(@TableRowBuilder<R> content: () -> Content) where R == Content.TableRowValue {
        self = .grouping(content())
    }
}

extension Group where Content: TableRowContent {
    /// Appends the group's rows.
    @MainActor
    public static func _appendRows(_ content: Self, to rows: inout _TableRowList<Content.TableRowValue>) {
        appendTableRows(content.content, to: &rows)
    }
}

// MARK: - Conditional

extension _ConditionalContent: TableRowContent
where
    TrueContent: TableRowContent, FalseContent: TableRowContent,
    TrueContent.TableRowValue == FalseContent.TableRowValue
{
    public typealias TableRowBody = Never

    /// Never called: a branch hands its rows to the table directly.
    public var tableRowBody: Never { fatalError("_ConditionalContent renders its rows directly") }
}

extension _ConditionalContent
where
    TrueContent: TableRowContent, FalseContent: TableRowContent,
    TrueContent.TableRowValue == FalseContent.TableRowValue
{
    /// Appends the rows of the branch taken.
    @MainActor
    public static func _appendRows(
        _ content: Self, to rows: inout _TableRowList<TrueContent.TableRowValue>
    ) {
        switch content {
        case .trueContent(let content): appendTableRows(content, to: &rows)
        case .falseContent(let content): appendTableRows(content, to: &rows)
        }
    }
}

// MARK: - ForEach

@MainActor extension ForEach: _TableRowValued where Content: TableRowContent {
    public typealias TableRowValue = Content.TableRowValue
}

@MainActor extension ForEach: TableRowContent where Content: TableRowContent {
    public typealias TableRowBody = Never

    /// Never called: a loop hands its rows to the table directly.
    public var tableRowBody: Never { fatalError("ForEach renders its rows directly") }

    /// Makes rows for each element of `data`, telling the elements apart by
    /// their `id`s from one update to the next.
    ///
    /// - Parameters:
    ///   - data: The rows' data, each element identified by its `id`.
    ///   - content: Builds the rows for one element.
    public init<V>(
        _ data: Data, @TableRowBuilder<V> content: @escaping (Data.Element) -> Content
    ) where ID == Data.Element.ID, V == Content.TableRowValue, Data.Element: Identifiable {
        self.init(storing: data, directID: { $0.id }, content: content)
    }

    /// Makes rows for each element of `data`, telling the elements apart by
    /// the property at `id` from one update to the next.
    ///
    /// - Parameters:
    ///   - data: The rows' data.
    ///   - id: Where in an element its identity is kept.
    ///   - content: Builds the rows for one element.
    public init<V>(
        _ data: Data, id: KeyPath<Data.Element, ID>,
        @TableRowBuilder<V> content: @escaping (Data.Element) -> Content
    ) where V == Content.TableRowValue {
        self.init(storing: data, id: id, content: content)
    }

    /// Makes a ``TableRow`` for each element of `data`.
    ///
    /// - Parameter data: The rows' data, each element identified by its `id`.
    public init(_ data: Data)
    where ID == Data.Element.ID, Content == TableRow<Data.Element>, Data.Element: Identifiable {
        self.init(storing: data, directID: { $0.id }, content: { TableRow($0) })
    }

    /// Makes rows for each number in `data`, each number its own identity.
    ///
    /// - Parameters:
    ///   - data: The numbers to make rows for.
    ///   - content: Builds the rows for one number.
    public init<V>(
        _ data: Range<Int>, @TableRowBuilder<V> content: @escaping (Int) -> Content
    ) where Data == Range<Int>, ID == Int, V == Content.TableRowValue {
        self.init(storing: data, directID: { $0 }, content: content)
    }
}

extension ForEach where Content: TableRowContent {
    /// Appends the rows built for each element, in order.
    ///
    /// Through the data's contiguous storage where it has some, as an array
    /// does: stepping through a collection of a type known only at run time
    /// asks its index type's metadata at every step (`index(after:)`, a range
    /// check), which a tree of rows paid for every row of every open branch
    /// on every pass. A buffer's elements are reached by an `Int`.
    ///
    /// And counted, an element at a time: a loop's `dropDestination(for:action:)`
    /// is told an offset into its collection, which is a row's number only
    /// where every element makes one row (``_TableLoopElementCount``).
    @MainActor
    public static func _appendRows(_ content: Self, to rows: inout _TableRowList<Content.TableRowValue>) {
        let makeRows = content.content
        let base = rows.count
        var made = _TableLoopElementCount()
        let appended: Void? = content.data.withContiguousStorageIfAvailable { elements in
            for index in elements.indices {
                appendTableRows(makeRows(unsafe elements[index]), to: &rows)
                made.element(endedAt: rows.count - base)
            }
        }
        if appended == nil {
            for element in content.data {
                appendTableRows(makeRows(element), to: &rows)
                made.element(endedAt: rows.count - base)
            }
        }
        // Only for a loop that is the list's rows from the first: an
        // insertion on it covers the list (``_TableRowList/addInsertion(accepts:perform:)``).
        if base == 0 { rows.noteLoopElements(ends: made.ends) }
    }
}

/// How many rows a loop's elements had made by the end of each, kept only
/// once some element has made other than one row: until then an element's
/// offset is its row's, and the usual loop pays a comparison an element.
struct _TableLoopElementCount {
    /// The elements counted.
    private var elements = 0

    /// The loop's rows by the end of each element, or `nil` while every
    /// element has made one.
    private(set) var ends: [Int]?

    /// Notes that the next element's rows end at `rows` of the loop's.
    mutating func element(endedAt rows: Int) {
        elements += 1
        if ends == nil {
            guard rows != elements else { return }
            ends = Array(1..<elements)
        }
        ends?.append(rows)
    }
}

// MARK: - DynamicTableRowContent

/// Row content that makes its rows from a collection.
///
/// ``ForEach`` is the conformer: its ``data`` is the collection its rows come
/// from.
@MainActor
public protocol DynamicTableRowContent: TableRowContent {
    /// The type of the collection the rows come from.
    associatedtype Data: Collection

    /// The collection the rows come from.
    var data: Data { get }
}

@MainActor extension ForEach: DynamicTableRowContent where Content: TableRowContent {}
