//  🖥️ TUI — A Terminal UI framework for Swift
//  CaseCompositionView.swift
//
//  Builds a perf case's page: its composition over its rows, in its
//  container. Every string shown is the rows' own or written here verbatim:
//  a case adds nothing to a translation table (B-PERFCASE-5).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

/// A case's whole page: the composition in its container.
struct CasePage: View {
    let composition: CaseComposition
    let container: CaseContainer
    let rows: CaseRows

    var body: some View {
        // `page`: the scene's settings, if any, are `CaseHost`'s, not a view's.
        let content = CaseCompositionView(composition: composition.page, rows: rows)
        switch container {
        case .alone, .none:
            AnyView(content)
        case .title:
            AnyView(ScrollView { VStack(alignment: .leading, spacing: 0) { Text(verbatim: Self.title); content } })
        case .bottom:
            AnyView(ScrollView { content }.defaultScrollAnchor(.bottom))
        case .sheet:
            AnyView(Text(verbatim: Self.title).sheet(isPresented: .constant(true)) { content })
        case .fixed:
            AnyView(
                VStack(alignment: .leading, spacing: 0) { Text(verbatim: Self.title); content }
                    .fixedSize(horizontal: false, vertical: true))
        case .stacked:
            AnyView(VStack(alignment: .leading, spacing: 0) { Text(verbatim: Self.title); content })
        }
    }

    /// The line of title a container puts over the composition.
    static let title = "perf case"
}

/// A composition over the case's rows.
struct CaseCompositionView: View {
    let composition: CaseComposition
    let rows: CaseRows

    var body: some View {
        switch composition {
        case .leaf(let leaf):
            AnyView(CaseLeafView(leaf: leaf, rows: rows))
        case .tabs(let parts):
            AnyView(
                TabView(selection: Binding(get: { rows.tab }, set: { rows.tab = $0 })) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        Tab(part.description, value: index) { Self(composition: part, rows: rows) }
                    }
                })
        case .split(let first, let second):
            AnyView(
                HSplitView {
                    Self(composition: first, rows: rows)
                    Self(composition: second, rows: rows)
                })
        case .followsPointer(let page), .sizeClasses(_, let page):
            // Never reached from `CasePage`, which draws `composition.page`:
            // the settings are the scene's (`CaseHost`).
            AnyView(Self(composition: page, rows: rows))
        default:
            // An adopted scenario is built once by
            // `CasePage.adopted(_:count:seed:)`, never here: a scenario's
            // `make` builds its model, and a body runs every frame. The
            // presentations and the navigation split share this arm, in a view
            // of their own: an arm each would deepen the switch's conditional
            // content, which moves the other cases' measure-memo misses (as
            // `CaseOutlineView`'s comment says).
            combined
        }
    }

    /// A presentation or a navigation split; never an adopted scenario.
    private var combined: AnyView {
        if composition.isAdopted { return AnyView(Text(verbatim: "an adopted scenario cannot be a part")) }
        return AnyView(CaseCombinedView(composition: composition, rows: rows))
    }
}

/// One leaf composition.
private struct CaseLeafView: View {
    let leaf: CaseLeaf
    let rows: CaseRows

    var body: some View {
        switch leaf {
        // One arm for both: an arm of its own nests the switch's later arms a
        // level deeper (see `default`), which moved chat-lazy-follow's, the
        // tabs', sheets' and editor-sheet-typing's measure-memo misses.
        case .listPlain, .listIcons, .listButtons, .listSections:
            list
        case .listSearch:
            AnyView(
                List(selection: selection) {
                    ForEach(rows.shown) { row in CaseListRow(title: rows.title(row), status: rows.status(row)) }
                }
                .searchable(text: Binding(get: { rows.query }, set: { rows.query = $0 })))
        case .tableFit5:
            AnyView(CaseTableView(rows: rows, wraps: false))
        case .tableWrap5:
            AnyView(CaseTableView(rows: rows, wraps: true))
        case .chatLazy:
            AnyView(
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows.rows) { row in CaseMessage(text: rows.message(row), leading: row.id.isMultiple(of: 2)) }
                })
        case .chatEager:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows.rows) { row in CaseMessage(text: rows.message(row), leading: row.id.isMultiple(of: 2)) }
                })
        // One arm for both: an arm of its own nests the switch's other arms a
        // level deeper (see `default`).
        case .editorWrap, .editorRich:
            editor
        default:
            // The outlines, and the controls, in views of their own: an arm
            // each nested the switch's content a level deeper for every leaf,
            // and moved the other cases' measure-memo misses.
            outlineOrControl
        }
    }

    /// A selectable `List` of the rows: one line each, or an icon, a title
    /// and a status (``CaseIconRow``), or a title and a button
    /// (``CaseButtonRow``); or one line each in three sections.
    private var list: AnyView {
        if leaf == .listSections {
            return AnyView(
                List(selection: selection) {
                    section(0)
                    section(1)
                    section(2)
                })
        }
        if leaf == .listButtons {
            return AnyView(
                List(selection: selection) {
                    ForEach(rows.rows) { row in CaseButtonRow(title: rows.title(row)) }
                })
        }
        if leaf == .listIcons {
            return AnyView(
                List(selection: selection) {
                    ForEach(rows.rows) { row in CaseIconRow(title: rows.title(row), status: rows.status(row)) }
                })
        }
        return AnyView(
            List(selection: selection) {
                ForEach(rows.rows) { row in CaseListRow(title: rows.title(row), status: rows.status(row)) }
            })
    }

    /// The `index`th third of the rows, under a header: a slice of the
    /// case's array, so the page copies no rows to make it.
    private func section(_ index: Int) -> some View {
        let count = rows.rows.count
        return Section {
            ForEach(rows.rows[(count * index / 3)..<(count * (index + 1) / 3)]) { row in
                CaseListRow(title: rows.title(row), status: rows.status(row))
            }
        } header: {
            Text(verbatim: CaseTableView.titles[index])
        }
    }

    /// The rows' text in a `TextEditor`: as a `String`, or as the
    /// `AttributedString` ``CaseRows/richDocument`` colours.
    private var editor: AnyView {
        if leaf == .editorRich {
            return AnyView(
                TextEditor(
                    text: Binding(get: { rows.richDocument }, set: { rows.richDocument = $0 }),
                    selection: Binding(get: { rows.richSelection }, set: { rows.richSelection = $0 })))
        }
        return AnyView(TextEditor(text: Binding(get: { rows.document }, set: { rows.document = $0 })))
    }

    /// An outline's page, or a control leaf's.
    private var outlineOrControl: AnyView {
        if leaf.isOutline { return AnyView(CaseOutlineView(leaf: leaf, rows: rows)) }
        return AnyView(CaseControlView(leaf: leaf, rows: rows))
    }

    private var selection: Binding<Int?> { Binding(get: { rows.selection }, set: { rows.selection = $0 }) }
}

/// The case's rows as a tree (``CaseRows/tree``), in a selectable `List` or
/// in a `Table` of three columns, as ``CaseLeaf`` says.
private struct CaseOutlineView: View {
    let leaf: CaseLeaf
    let rows: CaseRows

    var body: some View {
        switch leaf {
        // One arm for each pair, the app's expansion and the outline's own: an
        // arm of its own nests the switch's other arms a level deeper, which
        // moved outline-rows-stacked's memo misses. Without the app's expansion
        // (`nil`) the outline keeps its own, as `Table(_:children:)`,
        // `List(_:children:)` and `OutlineGroup` with no `expansion:` do.
        case .outlineTable, .outlineBound, .outlineOpen:
            AnyView(
                Table(
                    rows.tree, children: \.children,
                    expansion: leaf == .outlineTable ? nil : Binding(get: { rows.open }, set: { rows.open = $0 }),
                    selection: selection
                ) {
                    TableColumn(CaseTableView.titles[4]) { (node: CaseRows.Node) in Text(verbatim: rows.title(node.row)) }
                    TableColumn(CaseTableView.titles[2]) { (node: CaseRows.Node) in Text(verbatim: rows.status(node.row)) }
                    TableColumn(CaseTableView.titles[3]) { (node: CaseRows.Node) in
                        Text(verbatim: "\(rows.size(node.row))")
                    }
                })
        case .outlineRows:
            AnyView(
                Table(of: CaseRows.Node.self, selection: selection) {
                    TableColumn(CaseTableView.titles[4]) { (node: CaseRows.Node) in Text(verbatim: rows.title(node.row)) }
                    TableColumn(CaseTableView.titles[2]) { (node: CaseRows.Node) in Text(verbatim: rows.status(node.row)) }
                    TableColumn(CaseTableView.titles[3]) { (node: CaseRows.Node) in
                        Text(verbatim: "\(rows.size(node.row))")
                    }
                } rows: {
                    CaseNodeRows(nodes: rows.tree)
                })
        case .outlineSection, .outlineSectionBound:
            AnyView(
                List(selection: selection) {
                    Section {
                        OutlineGroup(
                            rows.tree, children: \.children, expansion: expansion(.outlineSectionBound)
                        ) { node in
                            CaseListRow(title: rows.title(node.row), status: rows.status(node.row))
                        }
                    }
                })
        // `outline.scroll` shares the list's arm, chosen in `listOrScroll`
        // rather than by an arm of its own, which would nest the switch's other
        // arms a level deeper and move outline-rows-stacked's memo misses.
        default:
            listOrScroll
        }
    }

    /// The default arm's view: the list of the tree, or for `outline.scroll`
    /// a bare `OutlineGroup` of ``CaseRows/forest`` as a `ScrollView`'s whole
    /// content. A plain property, not a view builder, so the choice adds no
    /// branch to the page's structure.
    private var listOrScroll: AnyView {
        if leaf == .outlineScroll {
            return AnyView(
                ScrollView {
                    OutlineGroup(rows.forest, children: \.children) { node in
                        CaseListRow(title: rows.title(node.row), status: rows.status(node.row))
                    }
                })
        }
        return AnyView(
            List(
                rows.tree, children: \.children, expansion: expansion(.outlineListBound), selection: selection
            ) { node in
                CaseListRow(title: rows.title(node.row), status: rows.status(node.row))
            })
    }

    private var selection: Binding<Int?> { Binding(get: { rows.selection }, set: { rows.selection = $0 }) }

    /// The app's expansion (``CaseRows/open``) on `bound`'s page; `nil`, the
    /// outline's own, on its twin's.
    private func expansion(_ bound: CaseLeaf) -> Binding<Set<Int>>? {
        leaf == bound ? Binding(get: { rows.open }, set: { rows.open = $0 }) : nil
    }
}

/// A tree's rows as bonsai writes its own (`NodeRows`): a `DisclosureTableRow`
/// for each branch, whose rows are this content again over its children, and a
/// `TableRow` for each leaf. The table keeps the branches' expansion.
private struct CaseNodeRows: TableRowContent {
    let nodes: [CaseRows.Node]

    var tableRowBody: some TableRowContent<CaseRows.Node> {
        ForEach(nodes) { node in
            if let children = node.children {
                DisclosureTableRow(node) { Self(nodes: children) }
            } else {
                TableRow(node)
            }
        }
    }
}

/// A list's row: its title, and its status at the trailing edge. `Equatable`,
/// so an unchanged row is served from the render cache, as an app's is.
private struct CaseListRow: View, Equatable {
    let title: String
    let status: String

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: title)
            Spacer()
            Text(verbatim: status).foregroundStyle(.secondary)
        }
    }
}

/// A list's row as a file browser or an inbox draws one: an icon before its
/// title, and its status at the trailing edge. `Equatable`, as
/// ``CaseListRow`` is.
private struct CaseIconRow: View, Equatable {
    let title: String
    let status: String

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: "▸")
            Text(verbatim: title)
            Spacer()
            Text(verbatim: status).foregroundStyle(.secondary)
        }
    }
}

/// A list's row with a button at its trailing edge, as a download list's or a
/// mail list's has: its title, a spacer and the button. `Equatable`, as
/// ``CaseListRow`` is, so the row memo serves it.
private struct CaseButtonRow: View, Equatable {
    let title: String

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: title)
            Spacer()
            Button("Open") {}
        }
    }
}

/// A message: its lines, on one side or the other, as a conversation alternates.
private struct CaseMessage: View, Equatable {
    let text: String
    let leading: Bool

    var body: some View {
        Text(verbatim: text)
            .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
    }
}

/// A five-column table of the rows: every column `.fit`, or the last wrapping.
private struct CaseTableView: View {
    let rows: CaseRows
    let wraps: Bool

    var body: some View {
        if wraps {
            Table(rows.rows, selection: selection) {
                TableColumn(Self.titles[0]) { (row: CaseRows.Row) in Text(verbatim: rows.name(row)) }
                TableColumn(Self.titles[1]) { (row: CaseRows.Row) in Text(verbatim: rows.slug(row)) }
                TableColumn(Self.titles[2]) { (row: CaseRows.Row) in Text(verbatim: rows.status(row)) }
                TableColumn(Self.titles[3]) { (row: CaseRows.Row) in Text(verbatim: "\(rows.size(row))") }
                TableColumn(Self.titles[4]) { (row: CaseRows.Row) in Text(verbatim: rows.message(row)) }
                    .lineLimit(3)
            }
        } else {
            Table(rows.rows, selection: selection) {
                TableColumn(Self.titles[0]) { (row: CaseRows.Row) in Text(verbatim: rows.name(row)) }.width(.fit)
                TableColumn(Self.titles[1]) { (row: CaseRows.Row) in Text(verbatim: rows.slug(row)) }.width(.fit)
                TableColumn(Self.titles[2]) { (row: CaseRows.Row) in Text(verbatim: rows.status(row)) }.width(.fit)
                TableColumn(Self.titles[3]) { (row: CaseRows.Row) in Text(verbatim: "\(rows.size(row))") }
                    .width(.fit)
                TableColumn(Self.titles[4]) { (row: CaseRows.Row) in Text(verbatim: rows.title(row)) }.width(.fit)
            }
        }
    }

    private var selection: Binding<Int?> { Binding(get: { rows.selection }, set: { rows.selection = $0 }) }

    /// Column titles, as strings rather than literals: a literal is a
    /// localization key, and a case adds none.
    static let titles = ["Name", "Slug", "Status", "Size", "Title"]
}

extension CasePage {
    /// An adopted scenario's page, built as `--bench` builds it — once, with
    /// the clock its pages read — or `nil` for a scenario or variant `Stress`
    /// does not have.
    @MainActor
    static func adopted(scenario: String, variant: String?, scale: Int, seed: UInt64) -> AnyView? {
        guard let found = Scenarios.byID(scenario) else { return nil }
        if let variant, !ScenarioVariants.variants(of: scenario).contains(where: { $0.id == variant }) { return nil }
        var config = StressConfig()
        config.scale = scale
        config.seed = seed
        config.variant = variant
        let built = found.drive?(config)?.view ?? found.make(config)
        return AnyView(built.environment(StressClock()))
    }
}
