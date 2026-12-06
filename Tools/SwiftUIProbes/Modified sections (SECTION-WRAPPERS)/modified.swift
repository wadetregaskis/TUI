// Whether a `Section` with modifiers on it is still a section to the
// containers that look for one, and whether the modifier reaches its parts.
//
// Two readings (`menus.swift` has a third, a `CommandMenu`):
// - `Group(sections:)`: how many sections the content has, and how many
//   header / content / footer subviews each carries;
// - a `List`: how many `NSTableView` rows SwiftUI made — a section's header,
//   each of its content views and its footer a row of its own.
//
// Build: xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 modified.swift -o "$TMPDIR/modified"
import SwiftUI
import AppKit

@MainActor var keep: [NSWindow] = []
@MainActor func host<V: View>(_ v: V, size: CGSize) -> NSHostingView<AnyView> {
    let h = NSHostingView(rootView: AnyView(v))
    h.frame = NSRect(origin: .zero, size: size)
    let w = NSWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless],
        backing: .buffered, defer: false)
    w.contentView = h
    w.orderFrontRegardless()
    keep.append(w)
    h.layoutSubtreeIfNeeded()
    return h
}
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

/// The sections `content` has, as `Group(sections:)` reads them.
struct SectionCount<Content: View>: View {
    let name: String
    let content: Content
    var body: some View {
        Group(sections: content) { sections in
            let line = sections.map { "h\($0.header.count)c\($0.content.count)f\($0.footer.count)" }
            Color.clear.onAppear { print("\(name): sections=\(sections.count) [\(line.joined(separator: " "))]") }
        }
    }
}

@MainActor func tables(in view: NSView) -> [NSTableView] {
    if let table = view as? NSTableView { return [table] }
    return view.subviews.flatMap { tables(in: $0) }
}

/// How many rows the `List` `content` makes: a section taken apart is a row
/// for its header, one for each of its content views and one for its footer.
@MainActor func listRows(_ name: String, _ content: some View) {
    let h = host(List { content }, size: CGSize(width: 300, height: 500))
    spin(0.5)
    h.layoutSubtreeIfNeeded()
    for table in tables(in: h) { print("\(name): rows=\(table.numberOfRows)") }
}

func section(_ title: String) -> some View {
    Section {
        Text("\(title) one")
        Text("\(title) two")
    } header: {
        Text("\(title) head")
    } footer: {
        Text("\(title) foot")
    }
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated { runViews() }
    }
}

@MainActor func runViews() {
    let cases: [(String, AnyView)] = [
        ("plain", AnyView(section("p"))),
        ("foregroundStyle", AnyView(section("f").foregroundStyle(.red))),
        ("tint", AnyView(section("t").tint(.blue))),
        ("disabled", AnyView(section("d").disabled(true))),
        ("padding", AnyView(section("p").padding())),
        ("opacity", AnyView(section("o").opacity(0.5))),
        ("font", AnyView(section("n").font(.title))),
        ("stack", AnyView(section("s").foregroundStyle(.red).disabled(true).tint(.blue))),
        ("ForEach rows", AnyView(ForEach(0..<2, id: \.self) { i in section("e\(i)").foregroundStyle(.red) })),
    ]
    for (name, content) in cases {
        _ = host(SectionCount(name: "sections \(name)", content: Group { Text("loose"); content }),
            size: CGSize(width: 300, height: 300))
        spin(0.2)
    }
    for (name, content) in cases {
        listRows("list \(name)", Group { Text("loose"); content })
    }
}
