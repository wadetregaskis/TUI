//  🖥️ TUI — A Terminal UI framework for Swift
//  TableOutlinePassTests.swift
//
//  A table whose tree is row content (`DisclosureTableRow`, a `ForEach` of
//  rows) flattens it once a pass at its place, and the pass's measures and
//  its draw share that outline (`RenderCache.composedOncePerPass`): each used
//  to list every open row again, and a table in a stack is measured before it
//  is drawn.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITables
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A table's outline of row content, once a pass")
struct TableOutlinePassTests {
    private struct Item: Identifiable {
        let id: String
    }

    /// Whether the folder shows its rows: the app's, as bonsai's is.
    @MainActor
    private final class Open {
        var isOpen = true
        var binding: Binding<Bool> {
            Binding(get: { self.isOpen }, set: { self.isOpen = $0 })
        }
    }

    /// The render loop's shape: an isolated cache, state storage, and the
    /// volatile-read tracker whose presence turns the pass's memos on.
    private func memoisedContext() -> RenderContext {
        var context = makeRenderContext(width: 40, height: 12)
        let storage = StateStorage()
        context.environment.stateStorage = storage
        context.stateStorage = storage
        context.environment.installVolatileReadTracker(VolatileReadTracker())
        return context
    }

    private func table(_ open: Open, folder: String = "Folder", files: [String] = ["a", "b", "c"]) -> some View {
        Table(of: Item.self) {
            TableColumn("Name", value: \Item.id)
        } rows: {
            DisclosureTableRow(Item(id: folder), isExpanded: open.binding) {
                ForEach(files.map(Item.init)) { TableRow($0) }
            }
        }
    }

    @Test("Measured and drawn in one pass, the outline is listed once")
    func measureAndDrawShareOneOutline() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let open = Open()
        let view = table(open)
        _ = measureChild(view, proposal: ProposedViewSize(width: 40, height: nil), context: context)
        _ = measureChild(view, proposal: ProposedViewSize(width: 30, height: 8), context: context)
        let drawn = renderToBuffer(view, context: context)

        #expect(cache.rowWork.listed == 4, "the folder and its three rows, once for the pass")
        #expect(drawn.lines.contains { $0.stripped.contains("c") })

        // The same picture as a table drawn with nothing kept.
        let fresh = renderToBuffer(table(Open()), context: makeRenderContext(width: 40, height: 12))
        #expect(drawn.lines.map(\.stripped) == fresh.lines.map(\.stripped))
    }

    /// A page of the app's own whose body makes the table, as a page's does.
    private struct Page: View {
        let open: Open
        var body: some View {
            Table(of: Item.self) {
                TableColumn("Name", value: \Item.id)
            } rows: {
                DisclosureTableRow(Item(id: "Folder"), isExpanded: open.binding) {
                    ForEach(["a", "b", "c"].map(Item.init)) { TableRow($0) }
                }
            }
        }
    }

    @Test("Under a title in a stack, which measures it before it draws it, the outline is listed once a pass")
    func inAStack() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let page = VStack(alignment: .leading, spacing: 0) {
            Text("title")
            Page(open: Open())
        }
        let drawn = renderToBuffer(page, context: context)
        #expect(drawn.lines.contains { $0.stripped.contains("c") })
        #expect(cache.rowWork.listed == 4, "the folder and its three rows, once for the pass")
        cache.beginRenderPass()
        _ = renderToBuffer(page, context: context)
        #expect(cache.rowWork.listed == 8, "and once for the next")
    }

    @Test("A branch closed between passes is flattened again, and shows closed")
    func aChangeBetweenPassesRebuilds() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let open = Open()
        let view = table(open)
        let before = renderToBuffer(view, context: context)
        #expect(before.lines.contains { $0.stripped.contains("b") })

        open.isOpen = false
        cache.beginRenderPass()
        _ = measureChild(view, proposal: ProposedViewSize(width: 40, height: nil), context: context)
        let after = renderToBuffer(view, context: context)
        #expect(!after.lines.contains { $0.stripped.contains(" b") }, "the folder's rows are gone")
        #expect(cache.rowWork.listed == 4 + 1, "four rows, then the folder alone")
    }

    /// Kept under the tree's first level (`_TableOutlineSource`): other rows
    /// there, in the same pass at the same place, are other rows beneath.
    @Test("Other rows at the same place in the same pass are flattened again")
    func anotherValueRebuilds() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let open = Open()
        _ = renderToBuffer(table(open), context: context)
        let other = renderToBuffer(table(open, folder: "Other", files: ["x", "y"]), context: context)

        #expect(other.lines.contains { $0.stripped.contains("y") })
        #expect(!other.lines.contains { $0.stripped.contains(" c") })
        #expect(cache.rowWork.listed == 4 + 3)
    }

    // MARK: - Table(_:children:) over roots it cannot keep from pass to pass

    /// A folder of a class: its rows can change under one array, so the
    /// table's outline of them is not kept from pass to pass.
    private final class Folder: Identifiable {
        let id: String
        var children: [Folder]?
        init(_ id: String, children: [Folder]? = nil) {
            self.id = id
            self.children = children
        }
    }

    /// A row of values whose page sorts them in its body: a new array each
    /// time the body is evaluated, as the draw evaluates it again.
    private struct Entry: Identifiable {
        let id: String
        var children: [Self]?
    }

    private struct ClassRows: View {
        let rows: [Folder]
        var body: some View {
            Table(rows, children: \.children, expansion: .constant(["top", "a", "b"])) {
                TableColumn("Name") { (row: Folder) in Text(verbatim: row.id) }
            }
        }
    }

    private struct SortedRows: View {
        let rows: [Entry]
        var body: some View {
            Table(rows.sorted { $0.id < $1.id }, children: \.children, expansion: .constant(["top", "a", "b"])) {
                TableColumn("Name") { (row: Entry) in Text(verbatim: row.id) }
            }
        }
    }

    /// `top`, with `a` and `b` under it and three files in each: nine rows open.
    private static func folders() -> [Folder] {
        [Folder("top", children: ["a", "b"].map { name in Folder(name, children: (1...3).map { Folder("\(name)\($0)") }) })]
    }

    /// Two roots, nine rows open (`top` with `a`/`b` and `tail`), so sorting
    /// them into a fresh array tests multi-root uncomparable buffers rather than
    /// the single-root reuse path (`TableOutlineCacheTests`).
    private static func entries() -> [Entry] {
        [
            Entry(
                id: "top",
                children: [
                    Entry(id: "a", children: (1...3).map { Entry(id: "a\($0)") }),
                    Entry(id: "b", children: (1...2).map { Entry(id: "b\($0)") }),
                ]),
            Entry(id: "tail"),
        ]
    }

    /// Seen failing without the pass's outline kept: each prepare (the
    /// stack's measures and the draw) flattened every open row again, 36
    /// rows a pass for these nine of a class, and 18 for the sorted rows
    /// (finding TABLES-5).
    @Test("A class's rows, or rows sorted in the body, are listed once a pass, not once a prepare")
    func uncomparableRootsOncePerPass() throws {
        for sorted in [false, true] {
            let context = memoisedContext()
            let cache = try #require(context.renderCache)
            let page = VStack(alignment: .leading, spacing: 0) {
                Text("title")
                if sorted { SortedRows(rows: Self.entries()) } else { ClassRows(rows: Self.folders()) }
            }
            let drawn = renderToBuffer(page, context: context)
            #expect(drawn.lines.contains { $0.stripped.contains("a2") }, "\(drawn.lines.map(\.stripped))")
            #expect(cache.rowWork.listed == 9, "sorted \(sorted): the nine open rows, once for the pass")
            cache.beginRenderPass()
            _ = renderToBuffer(page, context: context)
            #expect(cache.rowWork.listed == 18, "sorted \(sorted): and once for the next, which may differ")
        }
    }

    @Test("A class's rows changed in place between passes show the change")
    func classRowsChangedInPlace() throws {
        let context = memoisedContext()
        let cache = try #require(context.renderCache)
        let rows = Self.folders()
        let page = VStack(alignment: .leading, spacing: 0) {
            Text("title")
            ClassRows(rows: rows)
        }
        _ = renderToBuffer(page, context: context)
        rows[0].children?[0].children?.append(Folder("added"))
        rows[0].children?[1].children = nil
        cache.beginRenderPass()
        let lines = renderToBuffer(page, context: context).lines.map(\.stripped)
        #expect(lines.contains { $0.contains("added") }, "a row appended in place: \(lines)")
        #expect(!lines.contains { $0.contains("b1") }, "a branch made a leaf in place: \(lines)")
    }
}
