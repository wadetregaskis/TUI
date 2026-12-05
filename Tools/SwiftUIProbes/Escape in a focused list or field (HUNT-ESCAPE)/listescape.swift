// What Escape does to a focused List or Table that has a selection: whether
// the selection is cleared, and whether the key goes on to an exit command
// (`.onExitCommand`) around the list, as a page's "back" would hear it.
//
// A SwiftUI app with one WindowGroup; `CONTENT` picks the content: `multi`
// (a List bound to a Set), `single` (a List bound to an Optional), `field` (a
// TextField holding text, focused, in place of a list), `table`
// (a Table bound to a Set). The list is made first responder, two rows (one
// for `single`) are selected through the binding, Escape is pressed twice,
// and the selection and the exit command's count are reported after each.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 listescape.swift -o "$TMPDIR/listescape"
//   for c in multi single table field; do CONTENT=$c "$TMPDIR/listescape"; done
import AppKit
import SwiftUI

@MainActor enum Seen {
    static var multi: Set<Int> = []
    static var single: Int?
    static var exits = 0
    static var text = ""
    static var setMulti: ((Set<Int>) -> Void)?
    static var setSingle: ((Int?) -> Void)?
}

struct Row: Identifiable {
    let id: Int
    var name: String { "Row \(id)" }
}

struct Content: View {
    let kind: String
    @State private var multi: Set<Int> = []
    @State private var single: Int?
    @State private var text = "abc"
    private let rows = (0..<5).map(Row.init)

    var body: some View {
        Group {
            switch kind {
            case "table":
                Table(rows, selection: $multi) { TableColumn("Name", value: \.name) }
            case "field":
                TextField("Name", text: $text)
            case "single":
                List(rows, selection: $single) { Text($0.name) }
            default:
                List(rows, selection: $multi) { Text($0.name) }
            }
        }
        .onExitCommand { Seen.exits += 1 }
        .onChange(of: multi, initial: true) { _, now in Seen.multi = now }
        .onChange(of: single, initial: true) { _, now in Seen.single = now }
        .onChange(of: text, initial: true) { _, now in Seen.text = now }
        .onAppear {
            Seen.setMulti = { multi = $0 }
            Seen.setSingle = { single = $0 }
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
        .frame(minWidth: 400, minHeight: 300)
    }
}

@main
struct ListEscapeProbe: App {
    private let kind = ProcessInfo.processInfo.environment["CONTENT"] ?? "multi"

    init() {
        Steps.after(3) { Steps.run() }
    }

    var body: some Scene {
        WindowGroup { Content(kind: kind) }
    }
}

@MainActor enum Steps {
    static var window: NSWindow? { NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } }

    static func responder() -> String {
        guard let window else { return "no window" }
        guard let responder = window.firstResponder else { return "nil" }
        return String(describing: type(of: responder))
    }

    static func report(_ moment: String) {
        let multi = Seen.multi.sorted().map(String.init).joined(separator: ",")
        print(
            "\(moment): first responder = \(responder()); multi = [\(multi)]; "
                + "single = \(Seen.single.map(String.init) ?? "nil"); text = \"\(Seen.text)\"; exit commands = \(Seen.exits)")
    }

    static func pressEscape() {
        guard let window,
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)
        else { return }
        window.sendEvent(event)
    }

    static func tableView() -> NSTableView? {
        func find(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for subview in view.subviews {
                if let table = find(in: subview) { return table }
            }
            return nil
        }
        return window?.contentView.flatMap(find(in:))
    }

    static func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { work() } }
    }

    static func textField() -> NSTextField? {
        func find(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            for subview in view.subviews {
                if let field = find(in: subview) { return field }
            }
            return nil
        }
        return window?.contentView.flatMap(find(in:))
    }

    static func run() {
        let kind = ProcessInfo.processInfo.environment["CONTENT"] ?? "multi"
        print("content: \(kind); app active: \(NSApp.isActive)")
        if kind == "field" {
            guard let field = textField() else {
                print("no text field")
                NSApp.terminate(nil)
                return
            }
            window?.makeFirstResponder(field)
            after(0.5) {
                report("field focused")
                pressEscape()
                after(0.5) {
                    report("Escape")
                    pressEscape()
                    after(0.5) {
                        report("Escape again")
                        NSApp.terminate(nil)
                    }
                }
            }
            return
        }
        guard let table = tableView() else {
            print("no table view")
            NSApp.terminate(nil)
            return
        }
        window?.makeFirstResponder(table)
        if kind == "single" { Seen.setSingle?(2) } else { Seen.setMulti?([1, 2]) }
        after(0.5) {
            report("selected")
            pressEscape()
            after(0.5) {
                report("Escape")
                pressEscape()
                after(0.5) {
                    report("Escape again")
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
