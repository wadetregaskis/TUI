import AppKit
import SwiftUI

// LAZY-1206 E (2026-12-06): does `ScrollViewProxy.scrollTo(_:)` find an
// `.id(_:)` written inside a `ForEach` row, the row off screen? In an eager
// `VStack` in a `ScrollView`, a `LazyVStack` in a `ScrollView`, and a `List`.
//
// 100 rows, "row 0" to "row 99", `ForEach(0..<100, id: \.self)`, in a
// 300 × 200 point key window. Each run is one case, named by its arguments:
// the container, then where the tag `"t80"` is written:
//
// - element: no tag; `scrollTo(80)`, the row's own element id (the control);
// - row: `.id("t\(i)")` on the row's view, a tag that is not the element id;
// - inner: `.id("t\(i)")` on a `Text` inside the row's `HStack`.
//
// 0.6 s after the window appears the proxy scrolls to the target, and 1 s
// after that the scroll view's clip origin and the rows the container made
// since the scroll are printed. Run it as an app through `open`, so its
// window is key:
//
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 innerid.swift -o Probe.app/Contents/MacOS/Probe
//   (an Info.plist naming the executable, CFBundlePackageType APPL)
//   for c in eager lazy list; do for t in element row inner; do
//     open -W -n --stdout "$PWD/innerid.out" Probe.app --args $c $t; done; done

@MainActor func find<T: NSView>(_ v: NSView, _ t: T.Type) -> T? {
    if let s = v as? T { return s }
    for c in v.subviews { if let s = find(c, t) { return s } }
    return nil
}

@MainActor func origin(_ h: NSView) -> String {
    guard let sv = find(h, NSScrollView.self) else { return "none" }
    return "y=\(Int(sv.contentView.bounds.origin.y))"
}

enum Shape: String { case eager, lazy, list }
enum Tag: String { case element, row, inner }

@MainActor final class Seen {
    static var proxy: ScrollViewProxy?
    static var made: Set<Int> = []
}

struct Row: View {
    let index: Int
    let tag: Tag
    var body: some View {
        let _ = Seen.made.insert(index)
        switch tag {
        case .element: Text("row \(index)")
        case .row: Text("row \(index)").id("t\(index)")
        case .inner: HStack { Text("row"); Text("\(index)").id("t\(index)") }
        }
    }
}

struct Rows: View {
    let shape: Shape
    let tag: Tag

    var body: some View {
        ScrollViewReader { proxy in
            let _ = (Seen.proxy = proxy)
            content.frame(width: 300, height: 200)
        }
    }

    @ViewBuilder var content: some View {
        switch shape {
        case .eager: ScrollView { VStack { rows } }
        case .lazy: ScrollView { LazyVStack { rows } }
        case .list: List { rows }
        }
    }

    var rows: some View {
        ForEach(0..<100, id: \.self) { Row(index: $0, tag: tag) }
    }
}

final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
@MainActor func spin(_ s: Double = 0.4) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            let arguments = CommandLine.arguments
            let shape = arguments.count > 1 ? Shape(rawValue: arguments[1]) ?? .eager : .eager
            let tag = arguments.count > 2 ? Tag(rawValue: arguments[2]) ?? .element : .element
            let size = NSSize(width: 300, height: 200)
            let window = KeyWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 300), size: size),
                                   styleMask: [.titled], backing: .buffered, defer: false)
            let hosting = NSHostingView(rootView: Rows(shape: shape, tag: tag))
            hosting.frame = NSRect(origin: .zero, size: size)
            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            spin(0.6)
            let before = origin(hosting)
            Seen.made = []
            if tag == .element { Seen.proxy?.scrollTo(80, anchor: .top) } else { Seen.proxy?.scrollTo("t80", anchor: .top) }
            spin(1.0)
            let made = Seen.made.sorted()
            print("\(shape.rawValue) \(tag.rawValue): before \(before), after \(origin(hosting)),"
                  + " rows made since the scroll \(made.first.map(String.init) ?? "-")...\(made.last.map(String.init) ?? "-")"
                  + " (\(made.count)) active=\(NSApp.isActive) key=\(window.isKeyWindow)")
        }
    }
}
