//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBarNamesLeftOutTests.swift
//
//  The menu bar's closed menus, with TUI's own items drawn for the names of
//  their keys only when the list of shortcuts asks: every key does what it did,
//  and the list reads the same, as with every item drawn in every frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
import TUIMenus
import TUINavigation
import TUIPickers
import TUIPresentation
import TUITesting
import TUITextInput

// MARK: - Fixtures

/// What the fixtures' items did and read, reachable from an `App`.
private final class Probe: @unchecked Sendable {
    static let shared = Probe()
    var log: [String] = []
    var isEnabled = true
    var appeared = 0
    /// The focus manager of the app drawn last, which says whose key it is.
    weak var focus: FocusManager?

    func note(_ what: String) -> () -> Void {
        { self.log.append(what) }
    }
}

/// Notes the focus manager its content is drawn under, but for a backdrop's.
private struct FocusNoted<Content: View>: View {
    @Environment(\.focusManager) private var focus
    @ViewBuilder let content: Content

    var body: some View {
        if let focus, !focus.isBackdrop { Probe.shared.focus = focus }
        return content
    }
}

/// An item of the app's own, with state and an appearance.
private struct OwnItem: View {
    @State private var count = 0

    var body: some View {
        Button("Own \(count)") {
            count += 1
            Probe.shared.log.append("own \(count)")
        }
        .keyboardShortcut("o", modifiers: .control)
        .onAppear { Probe.shared.appeared += 1 }
    }
}

/// Commands of every kind: TUI's sets, and the app's, before and after TUI's own
/// items and on the same keys as them.
private struct EveryCommand: Commands {
    var body: some Commands {
        TextEditingCommands()
        DisplayCommands()
        ToolbarCommands()
        SidebarCommands()
        InspectorCommands()
        // The later of two names for a key is the one listed.
        CommandGroup(before: .appTermination) {
            Button("Before Quit") {}.keyboardShortcutHint(KeyboardShortcut("q", modifiers: .control))
        }
        CommandGroup(after: .pasteboard) {
            Button("After Paste") {}.keyboardShortcutHint(KeyboardShortcut("v", modifiers: .control))
            Button("Find Mine", action: Probe.shared.note("find")).keyboardShortcut("f", modifiers: .control)
        }
        CommandMenu("Kinds") {
            Button("Page Wins", action: Probe.shared.note("menu d")).keyboardShortcut("d", modifiers: .control)
            Button("Off", action: Probe.shared.note("off")).keyboardShortcut("e", modifiers: .control).disabled(true)
            Toggle("Toggle", isOn: Binding(get: { false }, set: { _ in Probe.shared.log.append("toggle") }))
                .keyboardShortcut("t", modifiers: .control)
            Picker("Pick", selection: Binding(get: { 0 }, set: { Probe.shared.log.append("pick \($0)") })) {
                Text("None").tag(0)
                Text("One").tag(1).keyboardShortcut("1", modifiers: .option)
            }
            Menu("Sub") {
                Button("Deep", action: Probe.shared.note("deep")).keyboardShortcut("u", modifiers: .control)
            }
            Button("Two Keys", action: Probe.shared.note("two"))
                .keyboardShortcut("y", modifiers: .command)
                .keyboardShortcutFallback("2", modifiers: .option)
            OwnItem()
            if Probe.shared.isEnabled {
                Button("Sometimes", action: Probe.shared.note("sometimes")).keyboardShortcut("b", modifiers: .control)
            }
        }
        // On keys that are asked about as a frame is drawn.
        CommandMenu("Asked") {
            Button("Tab", action: Probe.shared.note("tab")).keyboardShortcut(.tab, modifiers: [])
            Button("F6", action: Probe.shared.note("f6")).keyboardShortcut(KeyEquivalent("\u{F709}"), modifiers: [])
            Button("Quit Byte", action: Probe.shared.note("byte")).keyboardShortcut("\\", modifiers: .control)
        }
    }
}

/// The page every fixture app shows.
private struct Page: View {
    var sheet = false

    var body: some View {
        FocusNoted { buttons }
    }

    private var buttons: some View {
        VStack {
            Button("Page D", action: Probe.shared.note("page d")).keyboardShortcut("d", modifiers: .control)
            Button("Page G", action: Probe.shared.note("page g")).keyboardShortcut("g", modifiers: .control)
        }
        .sheet(isPresented: .constant(sheet)) {
            Button("Sheet D", action: Probe.shared.note("sheet d")).keyboardShortcut("d", modifiers: .control)
        }
        .toolbar {
            ToolbarItem(placement: .bottomBar) { StatusBar() }
            // A top bar and an inspector, without which TUI's commands for them are disabled and bind nothing.
            ToolbarItem(placement: .primaryAction) { Text("Top") }
        }
        .inspector(isPresented: .constant(false)) { Text("Inspector") }
    }
}

private struct EveryCommandApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Page() }
            .commands { EveryCommand() }
            .environment(\.keyboardShortcutsMatchCommand, true)
    }
}

private struct SheetApp: App {
    init() {}
    var body: some Scene { WindowGroup { Page(sheet: true) }.commands { EveryCommand() } }
}

/// The scene's own menus alone, and windows and scenes to list in them.
private struct WindowsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Page() }.commands { CommandMenu("Note") {} }
        Window("Other", id: "other") { Text("Other") }.keyboardShortcut("y", modifiers: .control)
    }
}

/// A scene that states its palette, so the menus' picker of one is disabled and
/// says why in its help.
private struct StatedPaletteApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { FocusNoted { Text("PAGE") } }.commands { DisplayCommands() }.palette(PaletteRegistry.all[1])
    }
}

/// The same, whose menus' pickers are the scene's own.
private struct StatedPaletteOwnMenusApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { FocusNoted { Text("PAGE") } }.commands { CommandMenu("Note") {} }.palette(PaletteRegistry.all[1])
    }
}

private struct PlainVariableApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { FocusNoted { Text("PAGE") } }
            .commands {
                CommandMenu("Note") {
                    Button("Act", action: Probe.shared.note("act")).keyboardShortcut("k", modifiers: .control)
                        .disabled(!Probe.shared.isEnabled)
                }
            }
    }
}

/// Where an app is when it is asked about its keys.
private enum Situation: CaseIterable {
    case closed, barMode, menuOpen, otherMenuOpen, narrow, overflowOpen
}

// MARK: - Tests

@MainActor
@Suite("Names of keys the menu bar leaves out of a frame", .serialized)
struct MenuBarNamesLeftOutTests {
    /// `app` after its first frames in `situation`, the menu bar leaving names out or not.
    private func launched<A: App>(_ app: A, _ situation: Situation = .closed, leavingNamesOut: Bool = true) -> TestApp {
        Probe.shared.log = []
        Probe.shared.isEnabled = true
        Probe.shared.appeared = 0
        Probe.shared.focus = nil
        let isNarrow = situation == .narrow || situation == .overflowOpen
        let test = TestApp(app, width: 100, height: 40)
        test.services.keyboardShortcuts.leavesNamesOut = leavingNamesOut
        // And a frame drawn under it.
        test.resize(width: isNarrow ? 50 : 110, height: 40)
        test.advance(by: .milliseconds(40))
        let keys: [Key] =
            switch situation {
            case .closed, .narrow: []
            case .barMode: [.f10]
            case .menuOpen: [.f10, .down]
            case .otherMenuOpen: [.f10, .right, .right, .down]
            case .overflowOpen: [.f10, .left, .down]
            }
        for key in keys {
            test.press(KeyEvent(key: key))
            test.advance(by: .milliseconds(40))
        }
        return test
    }

    /// Every key asked about: each letter, digit and few signs, and the named
    /// keys, alone and with the modifiers a terminal sends.
    private var events: [KeyEvent] {
        let typed = "abcdefghijklmnopqrstuvwxyz0123456789,\\|".map(Key.character)
        let named: [Key] = [.tab, .escape, .enter, .space, .left, .f1, .f2, .f5, .f6, .f7, .f10]
        return (typed + named).flatMap { key in
            [
                KeyEvent(key: key), KeyEvent(key: key, ctrl: true), KeyEvent(key: key, alt: true),
                KeyEvent(key: key, shift: true), KeyEvent(key: key, ctrl: true, alt: true),
                KeyEvent(key: key, ctrl: true, shift: true), KeyEvent(key: key, command: true),
                KeyEvent(key: key, alt: true, command: true), KeyEvent(key: key, ctrl: true, command: true),
            ]
        }
    }

    /// What `app` answers of every key, without the list being asked for: the
    /// questions a frame asks, then what a press of each runs.
    private func answers(_ app: TestApp) -> [String] {
        let registry = app.services.keyboardShortcuts
        guard let focus = Probe.shared.focus else {
            Issue.record("no focus manager was noted")
            return []
        }
        let asked = events.map { "\($0) \(registry.hasShortcut(for: $0)) \(registry.hasAppShortcut(for: $0, whereFocusIs: focus))" }
        let ran = events.map { event in
            Probe.shared.log = []
            let taken = registry.trigger(
                for: event, activePane: focus.activePaneID, reachesPage: !focus.activeSectionIsModal,
                modalSection: focus.activeModalSectionID)
            return "\(event) \(taken) \(Probe.shared.log)"
        }
        return asked + ran
    }

    /// The list of shortcuts in `app`, under each modal section and none, a
    /// row's command by the first row that is the same one's.
    private func listed(_ app: TestApp) -> [String] {
        let registry = app.services.keyboardShortcuts
        let focus = Probe.shared.focus
        var rows: [String] = []
        for section in [nil, focus?.activeModalSectionID] {
            let listing = registry.listing(activePane: focus?.activePaneID, modalSection: section)
            rows += listing.map { row in
                let first = listing.firstIndex { $0.command == row.command } ?? -1
                return "\(row.keys) \(row.title) \(row.menu ?? "-") \(first)"
            }
        }
        return rows
    }

    private func compare<A: App>(_ app: A, in situation: Situation, sourceLocation: SourceLocation = #_sourceLocation) {
        let late = launched(app, situation)
        #expect(!late.services.keyboardShortcuts.namesLeftOut.isEmpty, "nothing is left out", sourceLocation: sourceLocation)
        let lateScreen = late.screen.text
        let lateHelp = late.services.tooltipState.hasHelpOnScreen
        let lateRows = listed(late)
        let lateAnswers = answers(launched(app, situation))
        late.press(KeyEvent(key: .f1))
        late.advance(by: .milliseconds(40))

        let atOnce = launched(app, situation, leavingNamesOut: false)
        #expect(atOnce.services.keyboardShortcuts.namesLeftOut.isEmpty, sourceLocation: sourceLocation)
        #expect(atOnce.screen.text == lateScreen, sourceLocation: sourceLocation)
        #expect(atOnce.services.tooltipState.hasHelpOnScreen == lateHelp, sourceLocation: sourceLocation)
        let rows = listed(atOnce)
        #expect(!rows.isEmpty, sourceLocation: sourceLocation)
        #expect(rows == lateRows, sourceLocation: sourceLocation)
        let atOnceAnswers = answers(launched(app, situation, leavingNamesOut: false))
        #expect(atOnceAnswers.contains { $0.contains(" true") }, sourceLocation: sourceLocation)
        #expect(atOnceAnswers == lateAnswers, sourceLocation: sourceLocation)
        // And the list a person sees.
        atOnce.press(KeyEvent(key: .f1))
        atOnce.advance(by: .milliseconds(40))
        #expect(atOnce.screen.text == late.screen.text, sourceLocation: sourceLocation)
    }

    @Test("Every key and the list are the same as with every item drawn in the frame", arguments: Situation.allCases)
    fileprivate func sameAsDrawnInTheFrame(_ situation: Situation) {
        compare(EveryCommandApp(), in: situation)
        compare(WindowsApp(), in: situation)
    }

    @Test("And with a sheet up, or a palette the scene states")
    func sameUnderASheetAndAStatedPalette() {
        // Behind a sheet the bar is a picture of itself, and registers nothing.
        let late = launched(SheetApp())
        let atOnce = launched(SheetApp(), leavingNamesOut: false)
        #expect(listed(late) == listed(atOnce))
        #expect(answers(late) == answers(atOnce))
        compare(StatedPaletteApp(), in: .closed)
        compare(StatedPaletteOwnMenusApp(), in: .closed)
    }

    @Test("A menu's help still counts as help on the screen, which the Help menu's items go by")
    func helpOfAPickerTheSceneDecides() {
        #expect(launched(StatedPaletteApp()).services.tooltipState.hasHelpOnScreen)
        #expect(launched(StatedPaletteOwnMenusApp()).services.tooltipState.hasHelpOnScreen)
        #expect(!launched(WindowsApp()).services.tooltipState.hasHelpOnScreen)
    }

    @Test("TUI's own commands that bind a key are drawn in the frame, and run by it")
    func ownCommandsThatBindAKey() {
        let app = launched(EveryCommandApp())
        #expect(app.screen.contains("Top"), "\(app.screen)")
        app.press(KeyEvent(key: .character("t"), alt: true, command: true))
        app.advance(by: .milliseconds(40))
        #expect(!app.screen.contains("Top"), "\(app.screen)")
        #expect(app.services.keyboardShortcuts.hasShortcut(for: KeyEvent(key: .character("i"), ctrl: true, command: true)))
    }

    @Test("Frames, and keys pressed, leave the names out; the list finds them once; the next frame drops them")
    func ordinaryFramesDoNotLookForNames() {
        let app = launched(EveryCommandApp())
        let registry = app.services.keyboardShortcuts
        for key in [KeyEvent(key: .character("d"), ctrl: true), KeyEvent(key: .character("j")), KeyEvent(key: .left)] {
            app.press(key)
            app.advance(by: .milliseconds(40))
            #expect(registry.namesLeftOut.count == 1)
        }
        #expect(Probe.shared.log == ["page d"])
        #expect(registry.listing().contains { $0.title.contains("Quit") })
        #expect(registry.namesLeftOut.isEmpty)
        let count = registry.listing().count
        #expect(registry.listing().count == count)
        registry.beginRenderPass()
        #expect(registry.listing().isEmpty)
    }

    @Test("Finding the names keeps nothing in the app's state")
    func namesAreFoundOutsideTheFrame() {
        let app = launched(EveryCommandApp())
        let before = app.services.stateStorage.count
        _ = app.services.keyboardShortcuts.listing()
        #expect(app.services.stateStorage.count == before)
    }

    @Test("The app's own items are drawn in the frame: they appear, and keep their state")
    func appItemsAreInTheFrame() {
        let app = launched(EveryCommandApp())
        #expect(Probe.shared.appeared == 1)
        for _ in 0..<2 {
            app.press(KeyEvent(key: .character("o"), ctrl: true))
            app.advance(by: .milliseconds(40))
        }
        #expect(Probe.shared.log == ["own 1", "own 2"])
    }

    @Test("An app's command answers a key as the frame before it drew it")
    func judgedAsTheFrameDrewIt() {
        let app = launched(PlainVariableApp())
        let key = KeyEvent(key: .character("k"), ctrl: true)
        Probe.shared.isEnabled = false
        app.send(key)
        #expect(Probe.shared.log == ["act"])
        app.resize(width: 90, height: 40)
        app.advance(by: .milliseconds(40))
        app.send(key)
        #expect(Probe.shared.log == ["act"])
    }
}
