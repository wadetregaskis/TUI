// What does Return do on a List row that is a Button (the row's content, or
// the row's only control), with a selection and without one? Prints the
// selection and the buttons pressed after each key press and click
// (NR-BUTTONROW, 2026-11-30).
import AppKit
import SwiftUI

@MainActor final class Model: ObservableObject {
    @Published var sel: Int?
    @Published var setSel: Set<Int> = []
    @Published var pressed: [Int] = []
    func report() -> String {
        "sel=\(sel.map(String.init) ?? "nil") set=\(setSel.sorted()) pressed=\(pressed)"
    }
}

@MainActor func findTables(_ v: NSView) -> [NSTableView] {
    var out: [NSTableView] = []
    if let t = v as? NSTableView { out.append(t) }
    for s in v.subviews { out += findTables(s) }
    return out
}

@MainActor func spin(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor func key(_ w: NSWindow, _ name: String) {
    let (code, ch): (UInt16, String) = switch name {
    case "down": (125, String(UnicodeScalar(NSDownArrowFunctionKey)!))
    case "up": (126, String(UnicodeScalar(NSUpArrowFunctionKey)!))
    case "return": (36, "\r")
    case "enter": (76, "\u{3}")
    case "space": (49, " ")
    default: fatalError(name)
    }
    for type in [NSEvent.EventType.keyDown, .keyUp] {
        let ev = NSEvent.keyEvent(
            with: type, location: .zero,
            modifierFlags: name == "down" || name == "up" ? [.numericPad, .function] : [],
            timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: ch,
            charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!
        NSApp.sendEvent(ev)
    }
    spin(0.5)
}

@MainActor func click(_ w: NSWindow, _ table: NSTableView, row: Int) {
    let r = table.rect(ofRow: row)
    // Near the row's leading edge, where a button that is the row's content
    // draws its label.
    let p = table.convert(NSPoint(x: r.minX + 30, y: r.midY), to: nil)
    let events = [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { type in
        NSEvent.mouseEvent(
            with: type, location: p, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    // The up is queued first: a press on an NSButton tracks the mouse in a loop
    // of its own until an up arrives from the queue.
    NSApp.postEvent(events[1], atStart: false)
    NSApp.sendEvent(events[0])
    spin(0.6)
}

@MainActor func run<V: View>(_ title: String, _ m: Model, gestures: [String], @ViewBuilder view: () -> V) {
    print("=== \(title)")
    let h = NSHostingView(rootView: view().frame(width: 500, height: 300))
    h.frame = NSRect(x: 0, y: 0, width: 500, height: 300)
    let w = NSWindow(
        contentRect: NSRect(x: -3000, y: -3000, width: 500, height: 300), styleMask: [.titled],
        backing: .buffered, defer: false)
    w.contentView = h
    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    spin(0.8)
    guard let table = findTables(h).first else {
        print("no table")
        w.orderOut(nil)
        return
    }
    w.makeFirstResponder(table)
    print("rows", table.numberOfRows, "firstResponder is table:", w.firstResponder === table, "start:", m.report())
    for g in gestures {
        if g.hasPrefix("click") {
            click(w, table, row: Int(g.dropFirst(5))!)
        } else {
            key(w, g)
        }
        let responder = w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        print(" \(g):", m.report(), "table row:", table.selectedRow, "firstResponder:", responder)
    }
    w.orderOut(nil)
    spin(0.2)
}

/// A row whose content is a Button.
struct Plain: View {
    @ObservedObject var m: Model
    var body: some View {
        List(0..<3, id: \.self) { i in Button("row \(i)") { m.pressed.append(i) } }
    }
}

struct Selecting: View {
    @ObservedObject var m: Model
    var body: some View {
        List(0..<3, id: \.self, selection: $m.sel) { i in Button("row \(i)") { m.pressed.append(i) } }
    }
}

struct SelectingSet: View {
    @ObservedObject var m: Model
    var body: some View {
        List(0..<3, id: \.self, selection: $m.setSel) { i in Button("row \(i)") { m.pressed.append(i) } }
    }
}

/// A Button beside a Text: the row's only control.
struct OnlyControl: View {
    @ObservedObject var m: Model
    var body: some View {
        List(0..<3, id: \.self, selection: $m.sel) { i in
            HStack {
                Text("item \(i)")
                Spacer()
                Button("go") { m.pressed.append(i) }
            }
        }
    }
}

struct PlainStyle: View {
    @ObservedObject var m: Model
    var body: some View {
        List(0..<3, id: \.self, selection: $m.sel) { i in
            Button("row \(i)") { m.pressed.append(i) }.buttonStyle(.plain)
        }
    }
}

struct Disabled: View {
    @ObservedObject var m: Model
    var body: some View {
        List(0..<3, id: \.self, selection: $m.sel) { i in
            Button("row \(i)") { m.pressed.append(i) }.disabled(i == 1)
        }
    }
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            NSApplication.shared.setActivationPolicy(.accessory)
            let keys = ["down", "return", "enter", "space", "down", "return"]
            let clicks = ["click0", "click2"]
            var m = Model()
            run("A list without a selection, row = Button", m, gestures: keys + clicks) { Plain(m: m) }
            m = Model()
            run("B list with a single selection, row = Button", m, gestures: keys + clicks) { Selecting(m: m) }
            m = Model()
            run("C list with a set selection, row = Button", m, gestures: keys + clicks) { SelectingSet(m: m) }
            m = Model()
            run("D single selection, row = HStack { Text; Spacer; Button }", m, gestures: keys) {
                OnlyControl(m: m)
            }
            m = Model()
            run("E single selection, row = Button with .plain style", m, gestures: keys + clicks) {
                PlainStyle(m: m)
            }
            m = Model()
            run("F single selection, row 1's Button disabled", m, gestures: keys) { Disabled(m: m) }
        }
    }
}
