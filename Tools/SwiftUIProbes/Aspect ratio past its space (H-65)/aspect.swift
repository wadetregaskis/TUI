import SwiftUI
import AppKit

// aspect (hunt H-65, 2026-11-25): what SwiftUI lays out under `.aspectRatio(_:contentMode:)` where a fill is larger
// than its space (FMOD-5), and how wide a column is that holds a title over a fitted view at a stated height
// (FMOD-6). Output in aspect.out. Offscreen NSHostingView, the harness of "Flexible frames/ideal-placed.swift".
// 1 pt stands in for 1 cell; a ratio of 2 in points stands in for a square in cells twice as tall as wide.

@MainActor var keep: [NSWindow] = []
@MainActor func host<V: View>(_ v: V, _ size: CGSize) -> NSHostingView<V> {
    let h = NSHostingView(rootView: v)
    h.sizingOptions = []
    h.frame = NSRect(origin: .zero, size: size)
    let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    w.contentView = h
    w.orderFrontRegardless()
    keep.append(w)
    h.layoutSubtreeIfNeeded()
    return h
}
@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor final class Frames { static var d: [String: CGRect] = [:] }

struct Reader: View {
    let tag: String
    var body: some View {
        GeometryReader { p in
            let r = p.frame(in: .named("s"))
            let _ = MainActor.assumeIsolated { Frames.d[tag] = r }
            Color.clear
        }
    }
}

func box(_ w: CGFloat, _ h: CGFloat, _ tag: String) -> some View {
    Color.clear.frame(width: w, height: h).background(Reader(tag: tag))
}

func fmt(_ v: CGFloat) -> String {
    if v.isNaN { return "nan" }
    if !v.isFinite { return v > 0 ? "inf" : "-inf" }
    return v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v)
}

@MainActor func show<V: View>(_ label: String, _ v: V, _ tags: [String], size: CGSize) {
    Frames.d = [:]
    _ = host(v.coordinateSpace(name: "s"), size); spin()
    var parts: [String] = []
    for t in tags {
        let r = Frames.d[t] ?? .null
        parts.append("\(t).x=\(fmt(r.minX)) \(t).y=\(fmt(r.minY)) \(t).w=\(fmt(r.width)) \(t).h=\(fmt(r.height))")
    }
    print("\(label) || \(parts.joined(separator: " "))")
}

@MainActor func run() {
    print("== FMOD-5: a fill larger than its space, the content read inside the modifier (C), round it (A), the frame (F)")
    let fill = Reader(tag: "C").aspectRatio(2, contentMode: .fill).background(Reader(tag: "A"))
    show("fill(2) in frame(40,5)", fill.frame(width: 40, height: 5).background(Reader(tag: "F")), ["C", "A", "F"],
         size: CGSize(width: 40, height: 5))
    show("fill(2) in frame(40,5,.topLeading)",
         fill.frame(width: 40, height: 5, alignment: .topLeading).background(Reader(tag: "F")), ["C", "A", "F"],
         size: CGSize(width: 40, height: 5))
    show("fill(2) as root in 40x5", fill, ["C", "A"], size: CGSize(width: 40, height: 5))
    show("fill(2) in frame(10,20)", fill.frame(width: 10, height: 20).background(Reader(tag: "F")), ["C", "A", "F"],
         size: CGSize(width: 10, height: 20))

    print("== FMOD-6: a title (T) over a fitted view (A) in a column (V) offered 80x24")
    let column = VStack(spacing: 0) {
        box(5, 1, "T")
        Reader(tag: "C").aspectRatio(2, contentMode: .fit).background(Reader(tag: "A"))
    }
    .background(Reader(tag: "V"))
    show("VStack{title; fit(2)} in 80x24", column, ["T", "A", "V"], size: CGSize(width: 80, height: 24))
    show("HStack{VStack{title; fit(2)}; side} in 80x24", HStack(spacing: 0) { column; box(4, 1, "S") },
         ["A", "V", "S"], size: CGSize(width: 80, height: 24))
    show("VStack{title; fit(2)}.frame(height: 24) in 80x40", column.frame(height: 24), ["A", "V"],
         size: CGSize(width: 80, height: 40))
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    run()
}
