//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectMemoTests.swift
//
//  What type select reads of a list's rows during a typing burst is kept for
//  the burst's next key, and read again when the rows change (TYPESELECT-FAST).
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUILists
import TUITesting

@Observable
private final class Items: @unchecked Sendable {
    var items = (0..<300).map { Item(id: $0, name: "name \($0)") }
    var selection: Int?
}

private struct Item: Identifiable, Equatable {
    let id: Int
    var name: String
}

/// A row's name, written in place: the list's data — the array of these,
/// equal by identity, as a stored model's are — stays the same when one is
/// renamed, so type select keeps what the burst read.
@Observable
private final class ObservedName: Identifiable, Equatable, @unchecked Sendable {
    var name: String
    init(_ name: String) { self.name = name }
    static func == (lhs: ObservedName, rhs: ObservedName) -> Bool { lhs === rhs }
}

/// A row of the app's own that reads its name off the model in its `body`,
/// so type select, reading the row off its view, observes the read.
private struct ObservedNameRow: View {
    let item: ObservedName
    var body: some View { TypeSelectNamedRow(name: item.name) }
}

@MainActor
@Suite("Type select keeps what a burst read")
struct TypeSelectMemoTests {
    private static let names = (0..<300).map { "name \($0)" }

    @Test("Typing on after a prefix no row starts with reads no row again; a pause starts afresh")
    func burstReadsOnce() {
        let model = TypeSelectNames(Self.names)
        let app = TestApp(width: 40, height: 12) { TypeSelectNamesList(model: model) }
        app.press(.tab)
        _ = app.screen
        model.builds = 0
        app.type("q")
        let first = model.builds
        #expect(first >= Self.names.count, "\(first)")
        model.builds = 0
        app.type("x")
        #expect(model.builds < 40, "the second key built \(model.builds) rows")
        app.advance(by: .seconds(2))
        model.builds = 0
        app.type("q")
        #expect(model.builds >= Self.names.count, "a new burst built \(model.builds) rows")
    }

    @Test("A row renamed during the burst is found by its new name")
    func renamedRowIsReadAgain() {
        let model = TypeSelectNames(Self.names)
        let app = TestApp(width: 40, height: 12) { TypeSelectNamesList(model: model) }
        app.press(.tab)
        app.type("z")
        #expect(model.selection == nil || model.selection == 0)
        model.names[200] = "zebra"
        app.type("e")
        #expect(model.selection == 200, "\(String(describing: model.selection))")
    }

    @Test("A row of a list's data renamed during the burst is found by its new name")
    func renamedItemIsReadAgain() {
        let model = Items()
        let app = TestApp(width: 40, height: 12) {
            List(selection: Binding(get: { model.selection }, set: { model.selection = $0 })) {
                ForEach(model.items) { TypeSelectNamedRow(name: $0.name) }
            }
            .selectionFollowsCursor()
        }
        app.press(.tab)
        app.type("z")
        model.items[150].name = "zulu"
        app.type("u")
        #expect(model.selection == 150, "\(String(describing: model.selection))")
    }

    /// The memo is kept outside the render cache and learns of a change only
    /// from the size clear an observed write makes. Row 150 is off the window:
    /// nothing draws it, so the only scope watching its name is the one type
    /// select's reading armed. Unless the memo holds that reading's lease, the
    /// scope goes once nothing kept embeds the frame that read it — the next
    /// frame of the burst retires it — and the rename makes no size clear: the
    /// next key matched the old name (TSFAST-LEASE).
    @Test("A row whose observed name changes off the window during the burst is found by its new name")
    func observedRenameOffWindowIsReadAgain() {
        let items = (0..<300).map { ObservedName("name \($0)") }
        let selection = Selection()
        let app = TestApp(width: 40, height: 12) {
            List(selection: Binding(get: { selection.value }, set: { selection.value = $0 })) {
                ForEach(items) { ObservedNameRow(item: $0) }
            }
            .selectionFollowsCursor()
        }
        app.press(.tab)
        _ = app.screen
        // A burst first: this list's first scan learns one more type that
        // reads (measured: the cache's reading types went 3 → 4), and
        // learning one drops the whole cache at the next frame
        // (`RenderCache.noteReads`), which would take the memo with it.
        app.type("q")
        app.advance(by: .seconds(2))
        app.type("z")
        // A frame later in the burst, which draws the window and not row 150.
        app.advance(by: .milliseconds(200))
        items[150].name = "zulu"
        _ = app.screen
        app.type("u")
        #expect(selection.value == items[150].id, "\(String(describing: selection.value))")
    }
}

/// A list's selection, held outside the view.
@Observable
private final class Selection: @unchecked Sendable {
    var value: ObjectIdentifier?
}
