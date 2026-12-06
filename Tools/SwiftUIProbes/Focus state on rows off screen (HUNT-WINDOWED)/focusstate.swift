import AppKit
import SwiftUI

// HUNT-WINDOWED (2026-12-06): does a `@FocusState` binding set to a row that
// is not on screen focus it, and scroll it into view, and does
// `.defaultFocus` name one? And in a lazy stack, whose rows past the visible
// band have not been made, does the answer differ from an eager stack's?
//
// Each case hosts rows of text fields, "row 0" to "row 59", each
// `.focused($focus, equals: index)`, in a 300 × 200 point key window. With
// `binding`, the first field is focused, then the binding is set to 50 and
// the window run; with `default`, `.defaultFocus($focus, 50)` is on the
// stack and nothing else asks for the focus. Each prints the row whose field
// holds the focus, the binding's value as the view's body last saw it, and
// the scroll view's clip origin (`none` when SwiftUI made no NSScrollView).
// Text fields, because they take the focus without Full Keyboard Access.
//
// - lazy: ScrollView { LazyVStack { ForEach rows } };
// - eager: the same with a VStack, every row made;
// - grouped: Form { ForEach rows }.formStyle(.grouped); and with 400 rows,
//   past the 256 at which TUI's grouped form draws only its rows on screen.
//
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 focusstate.swift -o "$TMPDIR/focusstate"
//   "$TMPDIR/focusstate"

final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
@MainActor func spin(_ s: Double = 0.4) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor func find<T: NSView>(_ v: NSView, _ t: T.Type) -> T? {
    if let s = v as? T { return s }
    for c in v.subviews { if let s = find(c, t) { return s } }
    return nil
}

@MainActor func fields(_ v: NSView) -> [NSTextField] {
    var out: [NSTextField] = []
    if let f = v as? NSTextField, f.isEditable { out.append(f) }
    for c in v.subviews { out += fields(c) }
    return out
}

@MainActor func focusedRow(_ window: NSWindow) -> String {
    guard let responder = window.firstResponder else { return "nothing" }
    if let editor = responder as? NSTextView, editor.isFieldEditor,
       let field = editor.delegate as? NSTextField {
        return field.stringValue
    }
    if let field = responder as? NSTextField { return field.stringValue }
    return String(describing: type(of: responder))
}

@MainActor func origin(_ h: NSView) -> String {
    guard let sv = find(h, NSScrollView.self) else { return "none" }
    return "y=\(Int(sv.contentView.bounds.origin.y))"
}

@MainActor final class Probe: ObservableObject {
    @Published var request: Int?
    var seen: Int?? = nil
}

struct Row: View {
    let index: Int
    @State var text: String
    init(_ index: Int) { self.index = index; _text = State(initialValue: "row \(index)") }
    var body: some View { TextField("", text: $text) }
}

enum Shape { case lazy, eager, grouped }

struct Rows: View {
    let shape: Shape
    let count: Int
    let useDefault: Bool
    @ObservedObject var probe: Probe
    @FocusState private var focus: Int?

    var body: some View {
        probe.seen = .some(focus)
        return content
            .onChange(of: probe.request) { _, new in focus = new }
            .modifier(DefaultIf(on: useDefault, focus: $focus))
    }

    @ViewBuilder var content: some View {
        switch shape {
        case .lazy: ScrollView { LazyVStack { rows } }
        case .eager: ScrollView { VStack { rows } }
        case .grouped: Form { rows }.formStyle(.grouped)
        }
    }

    var rows: some View {
        ForEach(0..<count, id: \.self) { Row($0).focused($focus, equals: $0) }
    }
}

struct DefaultIf: ViewModifier {
    let on: Bool
    let focus: FocusState<Int?>.Binding
    func body(content: Content) -> some View {
        if on { content.defaultFocus(focus, 50) } else { content }
    }
}

@MainActor func run(_ name: String, _ shape: Shape, count: Int = 60, useDefault: Bool) {
    let size = NSSize(width: 300, height: 200)
    let window = KeyWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 300), size: size),
                           styleMask: [.titled], backing: .buffered, defer: false)
    let probe = Probe()
    let hosting = NSHostingView(rootView: Rows(shape: shape, count: count, useDefault: useDefault, probe: probe))
    hosting.frame = NSRect(origin: .zero, size: size)
    window.contentView = hosting
    window.makeKeyAndOrderFront(nil)
    spin(0.6)
    let made = fields(hosting).count
    var log = ["start: \(focusedRow(window)) binding=\(String(describing: probe.seen)) \(origin(hosting))"]
    if !useDefault {
        if let first = fields(hosting).first(where: { $0.stringValue == "row 0" }) {
            window.makeFirstResponder(first)
        }
        spin()
        log.append("row 0 focused: \(focusedRow(window)) binding=\(String(describing: probe.seen)) \(origin(hosting))")
        probe.request = 50
        spin(0.8)
        log.append("binding set to 50: \(focusedRow(window)) binding=\(String(describing: probe.seen)) \(origin(hosting))")
        probe.request = 3
        spin(0.8)
        log.append("binding set to 3: \(focusedRow(window)) binding=\(String(describing: probe.seen)) \(origin(hosting))")
    }
    print("\(name) (\(made) fields made at first)")
    for line in log { print("  " + line) }
    window.orderOut(nil)
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            print("macOS", ProcessInfo.processInfo.operatingSystemVersionString)
            for (name, shape) in [("lazy", Shape.lazy), ("eager", .eager), ("grouped", .grouped)] {
                run("\(name) binding", shape, useDefault: false)
                run("\(name) defaultFocus", shape, useDefault: true)
            }
            run("grouped 400 rows binding", .grouped, count: 400, useDefault: false)
            exit(0)
        }
    }
}
