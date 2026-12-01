import AppKit
import SwiftUI

// HUNT-TYPESELECT (bug hunt, 2026-11-30): what text a focused SwiftUI `List`
// on macOS finds a row by when the user types, for rows that are not a plain
// `Text`, and how its type select treats repeats, case, accents, sections,
// disabled rows and a `Table`'s columns.
//
// Each case is a list (or table) with a single selection, its table view the
// first responder; the selection is set, keys are sent through AppKit's route
// for a key window (as `Table keys, type select and expansion (APPFB)/appfb.swift`
// sends them), and the selection is printed after each.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 typeselect.swift -o "$TMPDIR/typeselect"
//   "$TMPDIR/typeselect"

@MainActor final class Model: ObservableObject {
    @Published var selection: String?
    @Published var on = false
    @Published var pick = 0
}

/// Rows of many kinds, each tagged with its name; "zero" first, so a letter's
/// first match is found after it.
struct KindsList: View {
    @ObservedObject var model: Model
    var body: some View {
        List(selection: $model.selection) {
            Text("zero").tag("zero")
            Button("bravo") {}.tag("bravo")
            Label("charlie", systemImage: "star").tag("charlie")
            Toggle("delta", isOn: $model.on).tag("delta")
            HStack { Image(systemName: "folder"); Text("echo") }.tag("echo")
            HStack { Text("42"); Text("foxtrot") }.tag("foxtrot")
            Picker("golf", selection: $model.pick) { Text("one").tag(0) }.tag("golf")
            Menu("hotel") { Button("x") {} }.tag("hotel")
            Link("india", destination: URL(string: "https://example.com")!).tag("india")
            HStack { Text("•"); Text("juliet") }.tag("juliet")
            Text("Kilo").tag("kilo")
            Text("émile").tag("emile")
            Text("Ölberg").tag("olberg")
            Text("日本").tag("nihon")
            Text("xenon").disabled(true).tag("xenon")
        }
    }
}

/// Rows sharing a first letter, for what typing it again does.
struct RepeatList: View {
    @ObservedObject var model: Model
    var body: some View {
        List(selection: $model.selection) {
            ForEach(["apple", "banana", "berry", "blueberry", "bob", "cherry"], id: \.self) { Text($0) }
        }
    }
}

/// Sections whose headers start with letters no row does.
struct SectionList: View {
    @ObservedObject var model: Model
    var body: some View {
        List(selection: $model.selection) {
            Section("Quebec") { Text("alpha").tag("alpha"); Text("bravo").tag("bravo") }
            Section("Romeo") { Text("charlie").tag("charlie") }
        }
    }
}

struct Person: Identifiable, Hashable {
    let id: String
    let city: String
}

/// A table of two columns, the second's text starting with letters the
/// first's does not.
struct TwoColumnTable: View {
    @ObservedObject var model: Model
    var body: some View {
        Table([Person(id: "alpha", city: "Madrid"), Person(id: "bravo", city: "Paris"),
               Person(id: "charlie", city: "Tokyo")], selection: $model.selection) {
            TableColumn("Name", value: \.id)
            TableColumn("City", value: \.city)
        }
    }
}

/// Which column a letter is found in first: row 0's second column or row
/// 1's first.
struct OrderTable: View {
    @ObservedObject var model: Model
    var body: some View {
        Table([Person(id: "alpha", city: "Bonn"), Person(id: "bravo", city: "Rome"),
               Person(id: "charlie", city: "Oslo")], selection: $model.selection) {
            TableColumn("Name", value: \.id)
            TableColumn("City", value: \.city)
        }
    }
}

final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
    if let match = view as? T { return match }
    for sub in view.subviews { if let match = find(type, in: sub) { return match } }
    return nil
}

@MainActor func post(_ characters: String, window: NSWindow, pause: Double) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
        let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0)!
        if window.isKeyWindow {
            NSApp.postEvent(event, atStart: false)
        } else {
            if type == .keyDown, window.performKeyEquivalent(with: event) { continue }
            window.sendEvent(event)
        }
    }
    spin(pause)
}

@MainActor func window<V: View>(_ view: V) -> KeyWindow {
    let window = KeyWindow(
        contentRect: NSRect(x: 200, y: 300, width: 420, height: 600), styleMask: [.titled],
        backing: .buffered, defer: false)
    window.contentView = NSHostingView(rootView: view)
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
    window.makeKey()
    spin(0.6)
    if let table = find(NSTableView.self, in: window.contentView!) { window.makeFirstResponder(table) }
    spin()
    return window
}

/// Sets the selection to `from`, types `keys` (a second and more apart when
/// `apart`, else a tenth of a second), and prints the selection after each.
@MainActor func run(_ label: String, _ model: Model, _ window: NSWindow, from: String?, keys: [String], apart: Bool = true) {
    model.selection = from
    spin(0.5)
    var seen: [String] = []
    for key in keys {
        post(key, window: window, pause: apart ? 1.5 : 0.1)
        seen.append("\(key)→\(model.selection ?? "none")")
    }
    spin(1.5)
    print("\(label), from \(from ?? "none"): \(seen.joined(separator: " "))")
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.regular)
            NSApp.finishLaunching()
            NSApp.activate(ignoringOtherApps: true)
            print("macOS", ProcessInfo.processInfo.operatingSystemVersionString)

            let model = Model()
            var w = window(KindsList(model: model))
            print("kinds: first responder \(type(of: w.firstResponder!))")
            for (letter, name) in [("b", "Button"), ("c", "Label with an icon"), ("d", "Toggle"),
                                   ("e", "HStack of an Image and a Text"), ("4", "HStack of a number and a Text"),
                                   ("f", "the second Text of an HStack of two"), ("g", "Picker"), ("h", "Menu"),
                                   ("i", "Link"), ("j", "HStack of a bullet and a Text"),
                                   ("k", "Text \"Kilo\" (case)"), ("é", "Text \"émile\""),
                                   ("o", "Text \"Ölberg\" (accent-insensitive?)"), ("日", "Text \"日本\""),
                                   ("x", "a disabled Text")] {
                run("\(name), typed \(letter)", model, w, from: "zero", keys: [letter])
            }
            w.orderOut(nil)

            w = window(RepeatList(model: model))
            run("repeat b b b, a tenth apart", model, w, from: "apple", keys: ["b", "b", "b"], apart: false)
            run("repeat b b b, 1.5 s apart", model, w, from: "apple", keys: ["b", "b", "b"])
            run("bl, a tenth apart", model, w, from: "apple", keys: ["b", "l"], apart: false)
            run("wrap: c then a", model, w, from: "bob", keys: ["c", "a"])
            run("first b from none", model, w, from: nil, keys: ["b"])
            w.orderOut(nil)

            w = window(SectionList(model: model))
            run("section header letters q, r, then c", model, w, from: "alpha", keys: ["q", "r", "c"])
            w.orderOut(nil)

            w = window(TwoColumnTable(model: model))
            run("table: second column's p, t, then first column's c", model, w, from: "alpha", keys: ["p", "t", "c"])
            w.orderOut(nil)

            w = window(OrderTable(model: model))
            run("table order: b from charlie (alpha/Bonn, bravo/Rome, charlie/Oslo)", model, w, from: "charlie", keys: ["b"])
            run("table, a letter inside words: l (no column starts with l; alpha, charlie and Oslo contain it)", model, w, from: "alpha", keys: ["l"])
            w.orderOut(nil)
            exit(0)
        }
    }
}
