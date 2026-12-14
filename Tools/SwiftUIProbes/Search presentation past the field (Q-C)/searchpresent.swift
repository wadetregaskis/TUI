// What `searchable(text:isPresented:)`'s `isPresented`, and the content's
// `isSearching`, become as the focus leaves a window's search field for the
// scopes or the results, by Tab and by a click, and what ends the search: the
// cancel button, emptying the field, Escape, the focus leaving with nothing
// typed, and the app writing the binding (Q-C, 2026-12-14).
//
// A SwiftUI app with one WindowGroup whose NavigationStack content, a List
// with a selection, is `.searchable(text:isPresented:)` with two
// `.searchScopes`, as `Search field focus and Escape` is. Each step is a key
// sent to the key window (`sendEvent`, as the keyboard delivers it), a click
// posted to the app's queue (a press and a release at a view's centre, as
// `Gestures (lane 17g)` posts them), or the app writing the binding; after
// each the probe prints the first responder, the query, the binding,
// `isSearching`, the scope, and how many scope buttons are on screen (macOS
// draws the scopes as buttons in a titlebar accessory under the toolbar).
// Tab never reaches them, so one step makes a scope button first responder
// directly, as the keyboard would if it did. It quits by itself.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 searchpresent.swift -o "$TMPDIR/searchpresent"
//   "$TMPDIR/searchpresent"; KEYS=full "$TMPDIR/searchpresent"
//
// `KEYS=full` makes `NSApp.isFullKeyboardAccessEnabled` answer yes in this
// process (keyboard navigation, under which Tab reaches every control), for
// a Mac whose own setting is off; the first line says which it is.
import AppKit
import SwiftUI

/// What the views saw last, readable from outside them.
@MainActor enum Seen {
    static var isSearching = false
    static var isPresented = false
    static var query = ""
    static var scope = ""
    static var setPresented: (Bool) -> Void = { _ in }
}

struct Row: Identifiable {
    let id: Int
    var name: String { "Row \(id)" }
}

struct Content: View {
    @State private var selection: Int?
    @Environment(\.isSearching) private var isSearching
    private let rows = (0..<8).map(Row.init)

    var body: some View {
        List(rows, selection: $selection) { Text($0.name) }
            .onChange(of: isSearching, initial: true) { _, now in Seen.isSearching = now }
    }
}

struct Window: View {
    @State private var query = ""
    @State private var isPresented = false
    @State private var scope = "all"

    var body: some View {
        NavigationStack {
            Content()
                .searchable(text: $query, isPresented: $isPresented)
                .searchScopes($scope) {
                    Text("All").tag("all")
                    Text("Names").tag("names")
                }
        }
        .frame(minWidth: 900, minHeight: 400)
        .onChange(of: query, initial: true) { _, now in Seen.query = now }
        .onChange(of: isPresented, initial: true) { _, now in Seen.isPresented = now }
        .onChange(of: scope, initial: true) { _, now in Seen.scope = now }
        .onAppear {
            let binding = $isPresented
            Seen.setPresented = { binding.wrappedValue = $0 }
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

@main
struct SearchPresentProbe: App {
    init() {
        if ProcessInfo.processInfo.environment["KEYS"] == "full" {
            // `-[NSApplication isFullKeyboardAccessEnabled]` answers yes, in
            // this process alone.
            let answer: @convention(block) (AnyObject) -> Bool = { _ in true }
            let selector = #selector(getter: NSApplication.isFullKeyboardAccessEnabled)
            if let method = class_getInstanceMethod(NSApplication.self, selector) {
                method_setImplementation(method, imp_implementationWithBlock(answer))
            }
        }
        Steps.after(3) { Steps.run(Steps.script, 0) }
    }

    var body: some Scene {
        WindowGroup { Window() }
    }
}

@MainActor enum Steps {
    static var window: NSWindow? { NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } }

    static func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { work() } }
    }

    // MARK: Finding views

    static func all<T: NSView>(_: T.Type) -> [T] {
        var found: [T] = []
        func walk(_ view: NSView) {
            if let view = view as? T { found.append(view) }
            view.subviews.forEach(walk)
        }
        if let frame = window?.contentView?.superview { walk(frame) }
        return found
    }

    static var searchField: NSSearchField? { all(NSSearchField.self).first }
    static var table: NSTableView? { all(NSTableView.self).first }
    /// The scope bar's buttons, All then Names: a SwiftUI view in a titlebar
    /// accessory under the toolbar (`NSTitlebarAccessoryClipView`).
    static var scopeButtons: [NSButton] {
        all(NSView.self).filter { String(describing: Swift.type(of: $0)) == "NSTitlebarAccessoryClipView" }
            .flatMap { clip in all(NSButton.self).filter { $0.isDescendant(of: clip) } }
    }

    static func onScreen(_ view: NSView?) -> Bool {
        guard let view, view.window != nil, !view.isHiddenOrHasHiddenAncestor else { return false }
        return view.visibleRect.width > 0 && view.visibleRect.height > 0
    }

    // MARK: Reporting

    static func responder() -> String {
        guard let window else { return "no window" }
        guard let responder = window.firstResponder else { return "nil" }
        if let editor = responder as? NSTextView, editor.isFieldEditor {
            let owner = editor.delegate.map { String(describing: type(of: $0)) } ?? "?"
            return "field editor of \(owner)"
        }
        if let button = responder as? NSButton, let index = scopeButtons.firstIndex(of: button) {
            return "scope button \(index == 0 ? "All" : "Names")"
        }
        return String(describing: type(of: responder))
    }

    static func report(_ moment: String) {
        print(
            "\(moment): first responder = \(responder()); query = \"\(Seen.query)\"; "
                + "isPresented = \(Seen.isPresented); isSearching = \(Seen.isSearching); "
                + "scope = \(Seen.scope); scope buttons on screen = \(scopeButtons.filter(onScreen).count)")
    }

    // MARK: Input

    /// A key, as the keyboard delivers it to the key window.
    static func press(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) {
        guard let window,
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)
        else { return }
        window.sendEvent(event)
    }

    static func tab() { press("\t", keyCode: 48) }
    static func escape() { press("\u{1B}", keyCode: 53) }

    /// A press and a release at `point` in `view`, posted to the queue so a
    /// tracking loop the press starts takes the release.
    static func click(_ view: NSView?, at point: NSPoint? = nil) {
        guard let view, let window = view.window else {
            print("  (nothing to click)")
            return
        }
        let local = point ?? NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let location = view.convert(local, to: nil)
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(
                with: kind, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)
            {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    static func clickRow(_ row: Int) {
        guard let table else { return click(nil) }
        let rect = table.rect(ofRow: row)
        click(table, at: NSPoint(x: rect.midX, y: rect.midY))
    }

    /// The scope bar's second button, Names.
    static func clickSecondScope() {
        let buttons = scopeButtons
        click(buttons.count > 1 ? buttons[1] : nil)
    }

    static func clickCancelButton() {
        guard let field = searchField, let cell = field.cell as? NSSearchFieldCell else { return click(nil) }
        let rect = cell.cancelButtonRect(forBounds: field.bounds)
        click(field, at: NSPoint(x: rect.midX, y: rect.midY))
    }

    static func typeText(_ text: String) { searchField?.currentEditor()?.insertText(text) }

    static func emptyByKeys() {
        guard let editor = searchField?.currentEditor() as? NSTextView else { return }
        editor.selectAll(nil)
        editor.deleteBackward(nil)
    }

    // MARK: The script

    static let script: [(String, @MainActor () -> Void)] = [
        ("search field clicked", { click(searchField) }),
        ("typed abc", { typeText("abc") }),
        ("Tab", { tab() }),
        ("Tab again", { tab() }),
        ("Tab a third time", { tab() }),
        ("Tab a fourth time", { tab() }),
        ("search field clicked", { click(searchField) }),
        ("results row 2 clicked", { clickRow(2) }),
        ("search field clicked", { click(searchField) }),
        ("scope Names made first responder", { _ = window?.makeFirstResponder(scopeButtons.last) }),
        ("search field clicked", { click(searchField) }),
        ("scope Names clicked", { clickSecondScope() }),
        ("search field clicked", { click(searchField) }),
        ("cancel button clicked", { clickCancelButton() }),
        ("search field clicked", { click(searchField) }),
        ("typed abc", { typeText("abc") }),
        ("field emptied by Select All, Delete", { emptyByKeys() }),
        ("search field clicked, empty", { click(searchField) }),
        ("Tab from the empty field", { tab() }),
        ("search field clicked, empty", { click(searchField) }),
        ("scope Names clicked, query empty", { clickSecondScope() }),
        ("scope Names made first responder, query empty", { _ = window?.makeFirstResponder(scopeButtons.last) }),
        ("search field clicked, empty", { click(searchField) }),
        ("results row 3 clicked, query empty", { clickRow(3) }),
        ("app sets isPresented = true", { Seen.setPresented(true) }),
        ("typed abc", { typeText("abc") }),
        ("app sets isPresented = false", { Seen.setPresented(false) }),
        ("app sets isPresented = true", { Seen.setPresented(true) }),
        ("typed abc", { typeText("abc") }),
        ("Tab", { tab() }),
        ("Escape in the results, query abc", { escape() }),
        ("search field clicked", { click(searchField) }),
        ("Escape with text", { escape() }),
    ]

    static func run(_ steps: [(String, @MainActor () -> Void)], _ index: Int) {
        if index == 0 {
            print(
                "app active: \(NSApp.isActive); full keyboard access: \(NSApp.isFullKeyboardAccessEnabled); "
                    + "toolbar items: \(window?.toolbar?.items.map(\.itemIdentifier.rawValue) ?? [])")
            report("at launch")
        }
        guard index < steps.count else {
            NSApp.terminate(nil)
            return
        }
        let (moment, action) = steps[index]
        action()
        after(0.6) {
            report(moment)
            run(steps, index + 1)
        }
    }
}
