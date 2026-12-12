// Does a modified Return press the `.defaultAction` button, or submit a
// focused field, when nothing binds the chord? And does a modified Space press
// a focused button? Prints what fired after each key (MODKEY-1, 2026-12-12).
import AppKit
import SwiftUI

@MainActor final class Model: ObservableObject {
    @Published var fired: [String] = []
    @Published var text = ""
    func report() -> String { "fired=\(fired) text=\(text.unicodeScalars.map { "U+" + String($0.value, radix: 16, uppercase: true) })" }
}

@MainActor func spin(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor func key(_ w: NSWindow, _ name: String) {
    let parts = name.split(separator: "-")
    let base = String(parts.last!)
    var flags: NSEvent.ModifierFlags = []
    for p in parts.dropLast() {
        switch p {
        case "ctrl": flags.insert(.control)
        case "opt": flags.insert(.option)
        case "shift": flags.insert(.shift)
        case "cmd": flags.insert(.command)
        default: fatalError(String(p))
        }
    }
    let (code, ch): (UInt16, String) = switch base {
    case "return": (36, "\r")
    case "space": (49, " ")
    default: fatalError(base)
    }
    for type in [NSEvent.EventType.keyDown, .keyUp] {
        let ev = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags,
            timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: ch,
            charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!
        NSApp.sendEvent(ev)
    }
    spin(0.4)
}

@MainActor func findViews<T: NSView>(_ v: NSView, _ type: T.Type) -> [T] {
    var out: [T] = []
    if let t = v as? T { out.append(t) }
    for s in v.subviews { out += findViews(s, type) }
    return out
}

@MainActor func run<V: View>(
    _ title: String, _ m: Model, keys: [String], focus: (NSView, NSWindow) -> Void, @ViewBuilder view: () -> V
) {
    print("=== \(title)")
    let h = NSHostingView(rootView: view().frame(width: 400, height: 200))
    h.frame = NSRect(x: 0, y: 0, width: 400, height: 200)
    let w = NSWindow(
        contentRect: NSRect(x: -3000, y: -3000, width: 400, height: 200), styleMask: [.titled],
        backing: .buffered, defer: false)
    w.contentView = h
    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    spin(0.8)
    focus(h, w)
    let responder = w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
    print("firstResponder:", responder)
    for k in keys {
        key(w, k)
        print(" \(k):", m.report())
    }
    w.orderOut(nil)
    spin(0.2)
}

struct DefaultOnly: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack {
            Text("A dialog")
            Button("OK") { m.fired.append("default") }.keyboardShortcut(.defaultAction)
        }
    }
}

struct FieldAndDefault: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack {
            TextField("T", text: $m.text).onSubmit { m.fired.append("submit") }
            Button("OK") { m.fired.append("default") }.keyboardShortcut(.defaultAction)
        }
    }
}

struct FieldWithoutSubmit: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack {
            TextField("T", text: $m.text)
            Button("OK") { m.fired.append("default") }.keyboardShortcut(.defaultAction)
        }
    }
}

struct FocusedButton: View {
    @ObservedObject var m: Model
    var body: some View {
        Button("Press") { m.fired.append("pressed") }
    }
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            NSApplication.shared.setActivationPolicy(.accessory)
            let returns = ["ctrl-return", "opt-return", "cmd-return", "ctrl-opt-return", "shift-return", "return"]
            let none: (NSView, NSWindow) -> Void = { _, _ in }
            let field: (NSView, NSWindow) -> Void = { h, w in
                if let f = findViews(h, NSTextField.self).first { w.makeFirstResponder(f) }
            }
            var m = Model()
            run("A default button, nothing focused", m, keys: returns, focus: none) { DefaultOnly(m: m) }
            m = Model()
            run("B field with onSubmit and a default button", m, keys: returns, focus: field) {
                FieldAndDefault(m: m)
            }
            m = Model()
            run("C field without onSubmit and a default button", m, keys: returns, focus: field) {
                FieldWithoutSubmit(m: m)
            }
            m = Model()
            run("D focused button (keyboard navigation may be off)", m,
                keys: ["ctrl-space", "opt-space", "shift-space", "space"],
                focus: { h, w in
                    if let b = findViews(h, NSButton.self).first { w.makeFirstResponder(b) }
                }
            ) { FocusedButton(m: m) }
        }
    }
}
