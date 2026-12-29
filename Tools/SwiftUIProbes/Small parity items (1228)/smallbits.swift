// Four small questions about what SwiftUI does, asked for TUI's open bug
// reports of 2026-12-28:
//
//   gradient    What a gradient of no colours, or no stops, paints: read as the
//               pixel in the middle of a red square it is drawn over.
//   disclosure  Where a DisclosureGroup's triangle sits beside a label four
//               lines tall, and whether the label can move it with an alignment
//               guide of its own.
//   reader      Whether an outer ScrollViewReader's proxy reaches a scroll view
//               standing in a second reader inside it.
//   columns     What a table makes of a saved column width and a saved hidden
//               state the column's declaration no longer allows.
//
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 smallbits.swift -o "$TMPDIR/smallbits"
//   "$TMPDIR/smallbits" | diff smallbits.out -
import AppKit
import SwiftUI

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
@MainActor func spin(_ s: Double = 0.4) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
    (view as? T).map { [$0] } ?? view.subviews.flatMap { all(type, in: $0) }
}

// MARK: gradient

@MainActor func middle<V: View>(_ name: String, _ v: V) {
    let renderer = ImageRenderer(content: Color(.sRGB, red: 1, green: 0, blue: 0).frame(width: 40, height: 40).overlay(v))
    guard let image = renderer.cgImage else { print("gradient \(name): no image"); return }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let c = rep.colorAt(x: 20, y: 20)?.usingColorSpace(.sRGB) else { return }
    func n(_ x: CGFloat) -> Int { Int((x * 255).rounded()) }
    print("gradient \(name): rgb(\(n(c.redComponent)), \(n(c.greenComponent)), \(n(c.blueComponent))) alpha \(n(c.alphaComponent))")
}

@MainActor func gradients() {
    let none = Gradient(colors: [])
    middle("linear, no colours", LinearGradient(colors: [], startPoint: .leading, endPoint: .trailing))
    middle("linear, no stops", LinearGradient(stops: [], startPoint: .leading, endPoint: .trailing))
    middle("linear, one colour", LinearGradient(colors: [.green], startPoint: .leading, endPoint: .trailing))
    middle("radial, no colours", RadialGradient(gradient: none, center: .center, startRadius: 0, endRadius: 20))
    middle("angular, no colours", AngularGradient(gradient: none, center: .center))
    middle("elliptical, no colours", EllipticalGradient(gradient: none))
    middle("Rectangle().fill(linear, no colours)", Rectangle().fill(LinearGradient(gradient: none, startPoint: .top, endPoint: .bottom)))
    middle("a block glyph in linear, no colours",
        Text("█").font(.system(size: 60)).foregroundStyle(LinearGradient(gradient: none, startPoint: .top, endPoint: .bottom)))
    middle("Canvas fill, linear, no colours", Canvas { context, size in
        context.fill(Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(none, startPoint: .zero, endPoint: CGPoint(x: 40, y: 0)))
    })
}

// MARK: disclosure

struct Lines: View {
    var guide = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { Text("CPU"); Text("Memory"); Text("Disk"); Text("Network") }
            .background(GeometryReader { p in
                let f = p.frame(in: .global)
                let _ = MainActor.assumeIsolated { label = f }
                Color.clear
            })
    }
}
@MainActor var label = CGRect.zero

@MainActor func disclosure<L: View>(_ name: String, _ l: L) {
    let h = host(DisclosureGroup(isExpanded: .constant(false)) { Text("x") } label: { l }.frame(width: 200), size: CGSize(width: 220, height: 120))
    spin()
    // The triangle: an NSButton where AppKit draws it, else the topmost and
    // bottommost dark pixels left of the label.
    let buttons = all(NSButton.self, in: h).map { $0.convert($0.bounds, to: h) }
    var ys: [Int] = []
    if let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) {
        h.cacheDisplay(in: h.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / h.bounds.width
        for y in 0..<rep.pixelsHigh {
            for x in 0..<Int((label.minX - 1) * scale) where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 {
                ys.append(Int(CGFloat(y) / scale)); break
            }
        }
    }
    let ink = ys.isEmpty ? "none" : "\(ys.min()!)...\(ys.max()!)"
    print("disclosure \(name): label y \(Int(label.minY.rounded()))...\(Int(label.maxY.rounded())), triangle ink y \(ink), buttons \(buttons.map { "y \(Int($0.minY))...\(Int($0.maxY))" })")
}

// MARK: reader

@MainActor var outerProxy: ScrollViewProxy?
@MainActor var innerProxy: ScrollViewProxy?
struct Nested: View {
    var inner: Bool
    @ViewBuilder var log: some View {
        ScrollView { VStack(spacing: 0) { ForEach(0..<200) { Text("line \($0)").frame(height: 20).id($0) } } }
    }
    var body: some View {
        ScrollViewReader { outer in
            let _ = MainActor.assumeIsolated { outerProxy = outer }
            VStack {
                Text("head")
                if inner {
                    ScrollViewReader { proxy in
                        let _ = MainActor.assumeIsolated { innerProxy = proxy }
                        log
                    }
                } else { log }
            }
        }
    }
}
@MainActor func readers() {
    for inner in [false, true] {
        let h = host(Nested(inner: inner), size: CGSize(width: 200, height: 220))
        spin()
        outerProxy?.scrollTo(150, anchor: .top)
        spin()
        let y = all(NSScrollView.self, in: h).first?.contentView.bounds.minY ?? -1
        print("reader \(inner ? "in a reader" : "alone"): after the outer proxy's scrollTo(150, .top), the content is at \(Int(y)) (row 150 is at 3000)")
        if inner {
            innerProxy?.scrollTo(50, anchor: .top)
            spin()
            let y = all(NSScrollView.self, in: h).first?.contentView.bounds.minY ?? -1
            print("reader in a reader: after the inner proxy's scrollTo(50, .top), at \(Int(y))")
        }
    }
}

// MARK: columns

struct Row: Identifiable { let id: Int; var name = "n"; var kind = "k" }
@MainActor final class Model: ObservableObject {
    @Published var custom = TableColumnCustomization<Row>()
    @Published var stage = 0
}
struct Columns: View {
    @ObservedObject var model: Model
    let rows = [Row(id: 0), Row(id: 1)]
    var body: some View {
        Table(rows, columnCustomization: $model.custom) {
            TableColumn("Name", value: \.name).customizationID("name")
            switch model.stage {
            case 0: TableColumn("Kind", value: \.kind).customizationID("kind")
            case 1: TableColumn("Kind", value: \.kind).width(60).customizationID("kind")
            case 2: TableColumn("Kind", value: \.kind).width(min: 40, max: 90).customizationID("kind")
            case 3: TableColumn("Kind", value: \.kind).customizationID("kind").disabledCustomizationBehavior(.resize)
            case 4: TableColumn("Kind", value: \.kind).customizationID("kind").disabledCustomizationBehavior(.visibility)
            default: TableColumn("Kind", value: \.kind).customizationID("kind").disabledCustomizationBehavior(.reorder)
            }
        }
    }
}
@MainActor func shown(_ h: NSView) -> String {
    guard let table = all(NSTableView.self, in: h).first else { return "no table" }
    return table.tableColumns.map { "\($0.title) \(Int($0.width))\($0.isHidden ? " hidden" : "")" }.joined(separator: ", ")
}
@MainActor func json(_ m: Model) -> String {
    let e = JSONEncoder(); e.outputFormatting = .sortedKeys
    return (try? e.encode(m.custom)).map { String(decoding: $0, as: UTF8.self) } ?? "?"
}
@MainActor func columns() {
    let model = Model()
    let h = host(Columns(model: model), size: CGSize(width: 500, height: 200))
    spin()
    print("columns at first: \(shown(h)); \(json(model))")
    if let table = all(NSTableView.self, in: h).first, let kind = table.tableColumns.last { kind.width = 300 }
    spin()
    print("columns, Kind resized to 300: \(shown(h)); \(json(model))")
    let saved = model.custom
    let names = ["", "width(60)", "width(min: 40, max: 90)", "disabled .resize"]
    for stage in 1...3 {
        let m = Model()
        m.custom = saved
        m.stage = stage
        let fresh = host(Columns(model: m), size: CGSize(width: 500, height: 200))
        spin()
        print("columns, saved 300, a new table declared \(names[stage]): \(shown(fresh)); \(json(m))")
    }
    var hidden = Model().custom
    hidden[visibility: "kind"] = .hidden
    for stage in [0, 4] {
        let m = Model()
        m.custom = hidden
        m.stage = stage
        let fresh = host(Columns(model: m), size: CGSize(width: 500, height: 200))
        spin()
        print("columns, saved hidden, declared \(stage == 0 ? "plain" : "disabled .visibility"): \(shown(fresh)); \(json(m))")
    }
}

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        gradients()
        disclosure("plain", Lines())
        disclosure("label's centre guide at its top", Lines().alignmentGuide(VerticalAlignment.center) { _ in 0 })
        disclosure("label's first baseline guide at its bottom", Lines().alignmentGuide(.firstTextBaseline) { $0.height })
        readers()
        columns()
        for window in keep { window.close() }
    }
}
