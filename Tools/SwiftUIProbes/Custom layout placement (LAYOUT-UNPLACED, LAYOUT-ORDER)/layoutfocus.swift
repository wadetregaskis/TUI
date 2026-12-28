// The order Tab moves the focus through a custom Layout's subviews: by the
// content's order, by where each was placed, or by the order `place` was
// called in?
//
// Three text fields a, b, c (content order) in a layout that puts them in a
// row. `slots` says which column each index gets (0 leftmost), `calls` the
// order `place` is called in. The window is keyable and off screen; the focus
// starts on a, Tab is posted three times, and each change of the focus is
// printed. The fields take Tab whether or not the off-screen window is the
// key window, which varies from run to run and is not printed.
//
//   swiftc -parse-as-library -target arm64-apple-macos15.0 layoutfocus.swift -o "$TMPDIR/layoutfocus"
//   "$TMPDIR/layoutfocus" | diff layoutfocus.out -
import AppKit
import SwiftUI

@MainActor var took: [String] = []

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct Row: Layout {
    let slots: [Int]
    let calls: [Int]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: 330, height: 30)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for index in calls {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + CGFloat(slots[index]) * 110, y: bounds.minY), anchor: .topLeading,
                proposal: ProposedViewSize(width: 100, height: 30))
        }
    }
}

struct Fields: View {
    let slots: [Int]
    let calls: [Int]
    @FocusState var focus: String?
    @State var text = ""

    var body: some View {
        Row(slots: slots, calls: calls) {
            ForEach(["a", "b", "c"], id: \.self) { name in
                TextField(name, text: $text).focused($focus, equals: name)
            }
        }
        .onAppear { focus = "a" }
        .onChange(of: focus) { took.append(focus ?? "none") }
    }
}

@MainActor func run(_ name: String, slots: [Int], calls: [Int]) async {
    took = []
    let window = KeyableWindow(
        contentRect: NSRect(x: 0, y: 0, width: 360, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: Fields(slots: slots, calls: calls).padding())
    window.makeKeyAndOrderFront(nil)
    window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
    try? await Task.sleep(for: .milliseconds(600))
    for _ in 0..<3 {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: "\t",
                    charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!, atStart: false)
        }
        try? await Task.sleep(for: .milliseconds(400))
    }
    print("\(name): focus went \(took.joined(separator: " "))")
    window.orderOut(nil)
    window.close()
}

@MainActor func script() async {
    setvbuf(stdout, nil, _IOLBF, 0)
    NSApp.activate(ignoringOtherApps: true)
    try? await Task.sleep(for: .milliseconds(500))
    await run("a b c left to right, placed 0,1,2", slots: [0, 1, 2], calls: [0, 1, 2])
    await run("a b c left to right, placed 2,1,0", slots: [0, 1, 2], calls: [2, 1, 0])
    await run("c b a left to right, placed 0,1,2", slots: [2, 1, 0], calls: [0, 1, 2])
    await run("c b a left to right, placed 2,1,0", slots: [2, 1, 0], calls: [2, 1, 0])
    await run("b c a left to right, placed 1,2,0", slots: [2, 0, 1], calls: [1, 2, 0])
    exit(0)
}

@main struct Main {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in await script() }
        app.run()
    }
}
