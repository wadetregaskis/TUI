import AppKit
import SwiftUI

// A key handler moves the focus (`focus = .b`); a second key is already queued
// right behind the first. Which view takes the second: the one that had the
// focus, or the one it was moved to? Every event is posted from inside one
// main-queue job, so they are queued together before AppKit dequeues the first.
// `paused` leaves 0.4 s between the keys, the check that the second view can
// take the key at all.

var took: [String] = []

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

enum Place: Hashable { case a, b, c }

// The handler on the container, or on each card; the cards a grey square or a text field.
struct Cards: View {
    var onEach = false
    var fields = false
    @FocusState var focus: Place?
    @State var chosen = Place.a
    @State var text = ""
    func move(_ press: KeyPress) -> KeyPress.Result {
        guard let place: Place = press.characters == "b" ? .b : press.characters == "c" ? .c : nil else { return .ignored }
        chosen = place
        focus = place
        took.append("\(press.characters) moves it")
        return .handled
    }
    func card(_ place: Place) -> some View {
        Group {
            if fields { TextField("t", text: $text) } else { Color.gray.frame(width: 50, height: 50).focusable() }
        }
        .focused($focus, equals: place)
        .onKeyPress(.return) { took.append("Return to \(place)"); return .handled }
        .onKeyPress(phases: .down) { onEach ? move($0) : .ignored }
    }
    var body: some View {
        HStack { card(.a); card(.b); card(.c) }
            .onKeyPress(phases: .down) { onEach ? .ignored : move($0) }
            .onAppear { focus = .a }
    }
}

struct Fields: View {
    @FocusState var focus: Place?
    @State var one = ""
    @State var two = ""
    var body: some View {
        VStack {
            TextField("one", text: $one).focused($focus, equals: .a).onSubmit { focus = .b }
            TextField("two", text: $two).focused($focus, equals: .b)
        }
        .frame(width: 200)
        .onAppear { focus = .a }
        .onChange(of: one) { took.append("one=\(one)") }
        .onChange(of: two) { took.append("two=\(two)") }
    }
}

@MainActor func run(_ name: String, _ view: some View, keys: [(String, UInt16)], paused: Bool) async {
    took = []
    let window = KeyableWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view)
    window.makeKeyAndOrderFront(nil)
    window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
    try? await Task.sleep(for: .milliseconds(500))
    for (characters, code) in keys {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!, atStart: false)
        }
        if paused { try? await Task.sleep(for: .milliseconds(400)) }
    }
    try? await Task.sleep(for: .milliseconds(500))
    print("\(name) \(paused ? "paused" : "batched") key=\(window.isKeyWindow): \(took)")
    window.orderOut(nil)
}

@MainActor func script() async {
    setvbuf(stdout, nil, _IOLBF, 0)
    NSApp.activate(ignoringOtherApps: true)
    try? await Task.sleep(for: .milliseconds(500))
    for paused in [true, false] {
        for onEach in [false, true] {
            for fields in [false, true] {
                let cards = Cards(onEach: onEach, fields: fields)
                let name = "\(fields ? "fields" : "cards"), handler on \(onEach ? "each" : "the container")"
                await run(name + ", one move, Return", cards, keys: [("b", 11), ("\r", 36)], paused: paused)
                await run(name + ", two moves, Return", cards, keys: [("b", 11), ("c", 8), ("\r", 36)], paused: paused)
            }
        }
        await run("onSubmit moves on, a letter", Fields(), keys: [("x", 7), ("\r", 36), ("y", 16)], paused: paused)
    }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in await script() }
app.run()
