//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuSectionTests.swift
//
//  A `Section` in a menu, as SwiftUI's macOS menus draw one (measured on
//  macOS 15.8, `Tools/SwiftUIProbes/Sections and subview counting/menuapp.swift`:
//  SwiftUI's own `NSMenu` read back): set
//  off by separators — none at the menu's top or bottom, never two in a row —
//  under its header as a section-header title, which is no item. Until then
//  a section in a menu was its parts (decisions B16): its header a line of
//  plain text among the items, nothing between the sections.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUICore

@testable import TUIApp
@testable import TUIFoundation
import TUIMenus
@testable import TUITestSupport
import TUIView

/// Which item ran.
@MainActor
private final class Chosen {
    var name: String?
}

@MainActor
@Suite("A section in a menu")
struct MenuSectionTests {

    private func harness(width: Int = 30, height: Int = 20) -> (TUIContext, RenderContext) {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        environment.applyRuntimeServices(from: tui)
        return (
            tui,
            RenderContext(
                availableWidth: width, availableHeight: height, environment: environment,
                tuiContext: tui)
        )
    }

    private func renderArmed(_ view: some View, tui: TUIContext, context: RenderContext) -> FrameBuffer {
        tui.mouseEventDispatcher.beginRenderPass()
        tui.keyEventDispatcher.clearHandlers()
        tui.stateStorage.beginRenderPass()
        tui.renderCache.beginRenderPass()
        context.environment.focusManager?.beginRenderPass()
        let buffer = renderToBuffer(view, context: context)
        let composited = buffer.compositingOverlays(
            maxWidth: context.availableWidth, maxHeight: context.availableHeight,
            palette: context.environment.palette)
        tui.mouseEventDispatcher.setRegions(composited.hitTestRegions)
        context.environment.focusManager?.endRenderPass()
        tui.stateStorage.endRenderPass()
        return buffer
    }

    @ViewBuilder
    private func items(_ chosen: Chosen) -> some View {
        Button("Loose") { chosen.name = "Loose" }
        Section("First") {
            Button("Apple") { chosen.name = "Apple" }
            Button("Pear") { chosen.name = "Pear" }
        }
        Section("Second") {
            Button("Leek") { chosen.name = "Leek" }
        }
    }

    /// The menu's rows, inside its border, each trimmed: a separator reads as
    /// `-`.
    private func rows(_ buffer: FrameBuffer) -> [String] {
        buffer.lines.dropFirst().dropLast().map(\.stripped)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "│ ")) }
            .filter { !$0.isEmpty }
            .map { $0.allSatisfy { $0 == "─" } ? "-" : $0 }
    }

    @Test("An inline menu sets each section off with separators, under its header")
    func inlineSections() {
        let (tui, context) = harness()
        let view = Menu("Food") { items(Chosen()) }.menuStyle(.inline)
        let drawn = rows(renderArmed(view, tui: tui, context: context))
        // The heading and its rule, then the items: one separator between the
        // loose item and the first section, one between the sections, none at
        // the end.
        #expect(drawn == ["Food", "-", "Loose", "-", "First", "Apple", "Pear", "-", "Second", "Leek"] as [String], "\(drawn)")
    }

    @Test("A pop-up menu sets each section off with separators, its header styled and no item")
    func popUpSections() throws {
        let (tui, context) = harness()
        let chosen = Chosen()
        let view = Menu("Food") { items(chosen) }
        _ = renderArmed(view, tui: tui, context: context)
        _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
        _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 2, y: 0))
        let popup = try #require(renderArmed(view, tui: tui, context: context).overlays.first).content
        #expect(rows(popup) == ["Loose", "-", "First", "Apple", "Pear", "-", "Second", "Leek"] as [String], "\(rows(popup))")
        // The header is drawn as a List's section header is: bold and dimmed.
        let header = try #require(popup.lines.first { $0.stripped.contains("First") })
        #expect(header.contains("\u{1B}[1;2;"), "\(header.debugDescription)")
    }

    @Test("A section that leads the menu adds no separator above it, and the keyboard steps over its header")
    func leadingSectionAndKeyboard() throws {
        let (tui, context) = harness()
        let chosen = Chosen()
        let view = Menu("Food") {
            Section("First") { Button("Apple") { chosen.name = "Apple" } }
            Divider()
            Section("Second") { Button("Leek") { chosen.name = "Leek" } }
            Button("Tail") { chosen.name = "Tail" }
        }
        _ = renderArmed(view, tui: tui, context: context)
        _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
        _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 2, y: 0))
        let popup = try #require(renderArmed(view, tui: tui, context: context).overlays.first).content
        // The app's own divider stands for the separator between the sections.
        #expect(rows(popup) == ["First", "Apple", "-", "Second", "Leek", "-", "Tail"] as [String], "\(rows(popup))")
        // From the last row, two Ups reach Apple: the header and the
        // separators between are no rows.
        #expect(tui.keyEventDispatcher.dispatch(KeyEvent(key: .end)))
        _ = renderArmed(view, tui: tui, context: context)
        for _ in 0..<2 {
            #expect(tui.keyEventDispatcher.dispatch(KeyEvent(key: .up)))
            _ = renderArmed(view, tui: tui, context: context)
        }
        #expect(tui.keyEventDispatcher.dispatch(KeyEvent(key: .enter)))
        #expect(chosen.name == "Apple", "chose \(chosen.name ?? "nothing")")
    }

    /// Sections a `ForEach` makes, each behind its row memo, and one under a
    /// modifier: the menu reads both as sections, by their types
    /// (`typeMayBeSection(_:)`), beside items that are none.
    @Test("A section a ForEach makes, or one under a modifier, is set off as a written one is")
    func loopedAndModifiedSections() throws {
        let (tui, context) = harness()
        let shelves = ["Fruit", "Veg"]
        let view = Menu("Food") {
            Button("Loose") {}
            ForEach(shelves, id: \.self) { shelf in
                Section(shelf) { Button("\(shelf) one") {} }
            }
            Section("Tinted") { Button("Plum") {} }.environment(\.isEnabled, true)
            Button("Tail") {}
        }
        _ = renderArmed(view, tui: tui, context: context)
        _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
        _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 2, y: 0))
        let popup = try #require(renderArmed(view, tui: tui, context: context).overlays.first).content
        #expect(
            rows(popup) == ["Loose", "-", "Fruit", "Fruit one", "-", "Veg", "Veg one", "-", "Tinted", "Plum", "-", "Tail"] as [String],
            "\(rows(popup))")
    }

    /// What `sectionParts(of:)` asks first, per type: a section's type, a
    /// modified section's and a row memo's round a section say a child may be
    /// one; an item's, a modified item's and a row memo's round an item say it
    /// is not.
    @Test("A child's type says whether it may be a section, through modifiers and the row memo")
    func typeSaysWhetherAChildMayBeASection() {
        let section = Section("S") { Text(verbatim: "x") }
        #expect(typeMayBeSection(section))
        #expect(typeMayBeSection(section.padding(.leading, 2)))
        #expect(typeMayBeSection(section.environment(\.isEnabled, true)))
        #expect(typeMayBeSection(_MemoizedRow(element: "a", content: section)))
        let button = Button("B") {}
        #expect(!typeMayBeSection(button))
        #expect(!typeMayBeSection(button.foregroundStyle(.red)))
        #expect(!typeMayBeSection(_MemoizedRow(element: "a", content: button)))
    }

    // MARK: - A section with a modifier on it (SECTION-WRAPPERS)

    /// SwiftUI's menu sets a modified section off as it does a bare one, the
    /// modifier on each of its items (`.disabled(true)` disables each:
    /// `Tools/SwiftUIProbes/Modified sections (SECTION-WRAPPERS)/menus.out`).
    @Test(
        "An inline menu sets a modified section off as it does a bare one",
        // A shortcut written on the section is each item's, and a menu shows
        // an item's shortcut beside it.
        arguments: SectionWrapperCase.all.filter { $0.drawsTextAsWritten && $0.name != "keyboardShortcut" })
    func modifiedSections(_ wrapper: SectionWrapperCase) {
        let (tui, context) = harness()
        func opened<V: View>(_ section: V) -> [String] {
            rows(
                renderArmed(
                    Menu("Food") {
                        Button("Loose") {}
                        section
                        Button("Tail") {}
                    }.menuStyle(.inline), tui: tui, context: context))
        }
        let drawn = opened(wrapper.apply(Section("First") { Button("Apple") {}; Button("Pear") {} }))
        #expect(drawn == ["Food", "-", "Loose", "-", "First", "Apple", "Pear", "-", "Tail"], "\(wrapper): \(drawn)")
    }

    @Test("A ForEach of modified sections is set off section by section")
    func loopOfModifiedSections() {
        let (tui, context) = harness()
        let view = Menu("Food") {
            ForEach(["Fruit", "Veg"], id: \.self) { shelf in
                Section(shelf) { Button("\(shelf) one") {} }.foregroundStyle(Color.red).disabled(shelf == "Veg")
            }
            Button("Tail") {}
        }.menuStyle(.inline)
        let drawn = rows(renderArmed(view, tui: tui, context: context))
        #expect(drawn == ["Food", "-", "Fruit", "Fruit one", "-", "Veg", "Veg one", "-", "Tail"], "\(drawn)")
    }

    @Test("A section's .disabled(true) reaches each of its items")
    func disabledReachesItems() throws {
        let (tui, context) = harness()
        let chosen = Chosen()
        let view = Menu("Food") {
            Section("First") { Button("Apple") { chosen.name = "Apple" } }.foregroundStyle(Color.red).disabled(true)
            Button("Tail") { chosen.name = "Tail" }
        }.menuStyle(.inline)
        let buffer = renderArmed(view, tui: tui, context: context)
        func click(_ word: String) throws {
            let y = try #require(buffer.lines.firstIndex { $0.stripped.contains(word) })
            _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 3, y: y))
            _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 3, y: y))
        }
        try click("Apple")
        #expect(chosen.name == nil, "a disabled section's item does nothing")
        _ = renderArmed(view, tui: tui, context: context)
        try click("Tail")
        #expect(chosen.name == "Tail", "the menu's other items still work")
    }
}
