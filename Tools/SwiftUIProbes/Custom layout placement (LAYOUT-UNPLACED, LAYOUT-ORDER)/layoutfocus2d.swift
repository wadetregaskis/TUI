// The order Tab moves the focus through views laid out in two dimensions: does
// it go along rows, down columns, or group by group, and how far out of line
// may two fields be and still make a row? layoutfocus.swift has the case of a
// single row, where it goes from left to right whatever the content's order.
//
// Text fields a, b, c, … (content order), 100 points wide and 22 high, at the
// points given, in a custom Layout or in SwiftUI's own stacks and grids. The
// focus starts on a, Tab is posted once a field, and each change is printed.
//
//   swiftc -parse-as-library -target arm64-apple-macos15.0 layoutfocus2d.swift -o "$TMPDIR/layoutfocus2d"
//   "$TMPDIR/layoutfocus2d" | diff layoutfocus2d.out -
import AppKit
import SwiftUI

@MainActor var took: [String] = []

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Puts each subview at a point of its own.
struct Points: Layout {
    let points: [CGPoint]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: 340, height: 220)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, point) in zip(subviews, points) {
            subview.place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), anchor: .topLeading,
                proposal: ProposedViewSize(width: 100, height: 22))
        }
    }
}

struct Field: View {
    let name: String
    var focus: FocusState<String?>.Binding
    @State private var text = ""

    init(_ name: String, _ focus: FocusState<String?>.Binding) {
        self.name = name
        self.focus = focus
    }

    var body: some View { TextField(name, text: $text).focused(focus, equals: name).frame(width: 100, height: 22) }
}

struct Host<Content: View>: View {
    @FocusState private var focus: String?
    @ViewBuilder let content: (FocusState<String?>.Binding) -> Content

    var body: some View {
        content($focus)
            .onAppear { focus = "a" }
            .onChange(of: focus) { took.append(focus ?? "none") }
    }
}

@MainActor func run<V: View>(_ name: String, tabs: Int, _ view: V) async {
    took = []
    let window = KeyableWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 280), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view.padding())
    window.makeKeyAndOrderFront(nil)
    window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
    try? await Task.sleep(for: .milliseconds(600))
    for _ in 0..<tabs {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: "\t",
                    charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!, atStart: false)
        }
        try? await Task.sleep(for: .milliseconds(250))
    }
    print("\(name): focus went \(took.joined(separator: " "))")
    window.orderOut(nil)
    window.close()
}

@MainActor func points(_ name: String, _ points: [(CGFloat, CGFloat)]) async {
    let names = "abcdefgh".prefix(points.count).map(String.init)
    await run(
        name, tabs: points.count,
        Host { focus in
            Points(points: points.map { CGPoint(x: $0.0, y: $0.1) }) {
                ForEach(names, id: \.self) { Field($0, focus) }
            }
        })
}

@MainActor func script() async {
    setvbuf(stdout, nil, _IOLBF, 0)
    NSApp.activate(ignoringOtherApps: true)
    try? await Task.sleep(for: .milliseconds(500))
    await points("two columns of two, content down each column", [(0, 0), (0, 60), (110, 0), (110, 60)])
    await points("uneven columns, the right one 11 lower", [(0, 0), (0, 60), (110, 11), (110, 71)])
    await points("uneven columns, the right one 30 lower", [(0, 0), (0, 60), (110, 30), (110, 90)])
    for lower in [2, 8, 11, 14, 20, 22, 24] as [CGFloat] {
        await points("a on the right, b on the left and \(Int(lower)) lower, c below", [(110, 0), (0, lower), (0, 90)])
    }
    await points("steps up to the right, each 8 higher", [(0, 16), (110, 8), (220, 0)])
    await run(
        "HStack of two VStacks", tabs: 4,
        Host { focus in
            HStack {
                VStack { Field("a", focus); Field("b", focus) }
                VStack { Field("c", focus); Field("d", focus) }
            }
        })
    await run(
        "a custom layout of two VStacks side by side", tabs: 4,
        Host { focus in
            Points(points: [CGPoint(x: 0, y: 0), CGPoint(x: 110, y: 0)]) {
                VStack { Field("a", focus); Field("b", focus) }
                VStack { Field("c", focus); Field("d", focus) }
            }
        })
    await run(
        "the same, each VStack a focus section", tabs: 4,
        Host { focus in
            Points(points: [CGPoint(x: 0, y: 0), CGPoint(x: 110, y: 0)]) {
                VStack { Field("a", focus); Field("b", focus) }.focusSection()
                VStack { Field("c", focus); Field("d", focus) }.focusSection()
            }
        })
    await run(
        "LazyHGrid of two rows", tabs: 4,
        Host { focus in
            LazyHGrid(rows: [GridItem(.fixed(30)), GridItem(.fixed(30))]) {
                ForEach(["a", "b", "c", "d"], id: \.self) { Field($0, focus) }
            }
        })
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
