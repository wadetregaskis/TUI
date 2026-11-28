import SwiftUI
import AppKit

// 2026-11-28 (hunt H-76: SCROLL-6, -8, -17, -18): four `Grid` and `LazyVGrid`
// questions the hunt could not answer from the earlier probe (`grid.swift`).
// Top-level code, after `grid.swift`. Sizes are in points, one point standing
// for one terminal cell as in the other probes; every leaf is a `Color` of a
// stated size or a `Wrap` (a `Layout` with no subviews that answers as a text of
// `natural` cells would: as wide as it is offered, up to `natural`, and as many
// lines tall as it takes). Frames are read in the grid's (or row's) named space.
// A cell's frame is read INSIDE its `.alignmentGuide`: a `.background` outside
// it would be centred on the cell's explicit centre guide, not its middle, and
// report a centre-guided cell displaced by its guide's change.
//
//   A. a cell unsized horizontally and wider than its column (`Wrap` of 11 in a
//      column of 2): does its row grow to the height it wraps to?
//   B. `HStack { Grid { … }; END }` where one column fills: who takes the width?
//   C. a cell with `.alignmentGuide`: does the grid honour it?
//   D. `LazyVGrid` of `[.flexible(minimum: m), .flexible()]` at stated widths.

@MainActor var keep: [NSWindow] = []
@MainActor func host<V: View>(_ v: V, size: CGSize) {
    let h = NSHostingView(rootView: v)
    h.frame = NSRect(origin: .zero, size: size)
    let w = NSWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless],
        backing: .buffered, defer: false)
    w.contentView = h
    w.orderFrontRegardless()
    keep.append(w)
    h.layoutSubtreeIfNeeded()
}
@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor final class Record {
    static var frames: [String: CGRect] = [:]
    static var asked: [String: [String]] = [:]
}

func n(_ v: CGFloat) -> String {
    if v.isInfinite { return "inf" }
    return abs(v - v.rounded()) < 0.01 ? String(Int(v.rounded())) : String(format: "%.2f", v)
}

struct Measured: ViewModifier {
    let name: String
    let space: String
    func body(content: Content) -> some View {
        content.background(GeometryReader { p in
            let f = p.frame(in: .named(space))
            let _ = MainActor.assumeIsolated { Record.frames[name] = f }
            Color.clear
        })
    }
}

extension View {
    func probe(_ name: String, in space: String = "s") -> some View { modifier(Measured(name: name, space: space)) }
}

/// A leaf that answers as text of `natural` cells: as wide as it is offered (up
/// to `natural`) and as many lines tall as wrapping into that width takes.
/// Records every width it is asked about.
struct Wrap: Layout {
    let name: String
    let natural: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        MainActor.assumeIsolated {
            let entry = proposal.width.map(n) ?? "nil"
            if Record.asked[name]?.last != entry { Record.asked[name, default: []].append(entry) }
        }
        guard let w = proposal.width, w < natural else { return CGSize(width: natural, height: 1) }
        let width = max(1, w.rounded(.down))
        return CGSize(width: width, height: (natural / width).rounded(.up))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
}

func leaf(_ w: CGFloat, _ h: CGFloat = 1) -> some View { Color.clear.frame(width: w, height: h) }

@MainActor func frame(_ name: String) -> String {
    guard let f = Record.frames[name] else { return "\(name)=none" }
    return "\(name)=\(n(f.width))x\(n(f.height))@\(n(f.minX)),\(n(f.minY))"
}

/// Hosts `v` at `width` (top-leading in a large window), or at its ideal size
/// when `width` is nil, and prints the named frames.
@MainActor func run<V: View>(_ label: String, width: CGFloat?, names: [String], @ViewBuilder _ v: () -> V) {
    Record.frames = [:]
    Record.asked = [:]
    let content = v().coordinateSpace(name: "s").probe("whole")
    let size = CGSize(width: 1200, height: 600)
    if let width {
        host(content.frame(width: width, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading), size: size)
    } else {
        host(content.fixedSize().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading), size: size)
    }
    spin()
    var out = "\(label)\t[\(width.map(n) ?? "ideal")]\t\(frame("whole"))"
    for name in names { out += "\t\(frame(name))" }
    print(out)
    for (name, widths) in Record.asked.sorted(by: { $0.key < $1.key }) {
        print("  asked\t\(name)\t\(widths.joined(separator: ","))")
    }
}

/// Passes its one child through, printing its answer to each proposal.
struct Answers: Layout {
    let name: String
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(proposal)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let s = subviews[0]
        let asks: [(String, ProposedViewSize)] = [
            ("nil", .unspecified), ("0", .zero), ("inf", .infinity),
            ("40", ProposedViewSize(width: 40, height: nil)),
        ]
        let text = asks.map { "\($0.0)→\(n(s.sizeThatFits($0.1).width))x\(n(s.sizeThatFits($0.1).height))" }
        MainActor.assumeIsolated { print("  answers\t\(name)\t\(text.joined(separator: " "))") }
        s.place(at: bounds.origin, proposal: proposal)
    }
}

extension HorizontalAlignment {
    private enum Decimal: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[HorizontalAlignment.trailing] }
    }
    static let decimal = HorizontalAlignment(Decimal.self)
}

MainActor.assumeIsolated {
    // MARK: A
    for width: CGFloat? in [nil, 30, 3] {
        run("A unsized wide cell", width: width, names: ["r0c0", "r0c1", "r1c0", "r1c1"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow { leaf(2).probe("r0c0"); leaf(1).probe("r0c1") }
                GridRow {
                    Wrap(name: "r1c0", natural: 11) {}.gridCellUnsizedAxes(.horizontal).probe("r1c0")
                    leaf(1).probe("r1c1")
                }
            }
        }
    }
    // The same in real text (monospaced, 20 pt): reported in points, read by
    // the line count only.
    let font = Font.system(size: 20, design: .monospaced)
    for width: CGFloat? in [nil, 600] {
        run("A unsized wide Text", width: width, names: ["r0c0", "r1c0"]) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
                GridRow { Text("aa").probe("r0c0"); Text("b") }
                GridRow { Text("a long cell").gridCellUnsizedAxes(.horizontal).probe("r1c0"); Text("b") }
            }
            .font(font)
        }
    }
    run("A one line", width: nil, names: ["line"]) { Text("x").font(font).probe("line") }

    // MARK: B
    func filling() -> some View {
        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(4).probe("c0"); leaf(1).frame(maxWidth: .infinity, alignment: .leading).probe("c1") }
        }
    }
    func rigid() -> some View {
        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(4).probe("c0"); leaf(1).probe("c1") }
        }
    }
    run("B filling grid then END", width: 40, names: ["grid", "c0", "c1", "end"]) {
        HStack(spacing: 0) { filling().probe("grid"); leaf(3).probe("end") }
    }
    run("B rigid grid then END", width: 40, names: ["grid", "c0", "c1", "end"]) {
        HStack(spacing: 0) { rigid().probe("grid"); leaf(3).probe("end") }
    }
    run("B filling grid then filling", width: 40, names: ["grid", "c1", "other"]) {
        HStack(spacing: 0) {
            filling().probe("grid"); leaf(1).frame(maxWidth: .infinity).probe("other")
        }
    }
    run("B filling grid in VStack", width: 40, names: ["grid", "c1", "end"]) {
        VStack(alignment: .leading, spacing: 0) { filling().probe("grid"); leaf(3).probe("end") }
    }
    run("B answers", width: 40, names: []) {
        HStack(spacing: 0) { Answers(name: "filling") { filling() }; Answers(name: "rigid") { rigid() } }
    }

    // MARK: C
    run("C leading guides", width: nil, names: ["grid", "g0", "g1", "g2", "n0", "s0", "s1", "s2"]) {
        VStack(alignment: .leading, spacing: 0) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow { leaf(3).probe("g0").alignmentGuide(.leading) { _ in 0 }; leaf(1).probe("n0") }
                GridRow { leaf(5).probe("g1").alignmentGuide(.leading) { _ in 2 }; leaf(1) }
                GridRow { leaf(4).probe("g2").alignmentGuide(.leading) { _ in -1 }; leaf(1) }
            }
            .probe("grid")
            VStack(alignment: .leading, spacing: 0) {
                leaf(3).probe("s0").alignmentGuide(.leading) { _ in 0 }
                leaf(5).probe("s1").alignmentGuide(.leading) { _ in 2 }
                leaf(4).probe("s2").alignmentGuide(.leading) { _ in -1 }
            }
        }
    }
    run("C center guides, column alignment", width: nil, names: ["g0", "g1", "g2", "n0"]) {
        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow {
                leaf(3).probe("g0").alignmentGuide(HorizontalAlignment.center) { _ in 0 }.gridColumnAlignment(.center)
                leaf(1).probe("n0")
            }
            GridRow { leaf(9).probe("g1"); leaf(1) }
            GridRow { leaf(4).probe("g2").alignmentGuide(HorizontalAlignment.center) { $0.width }; leaf(1) }
        }
    }
    run("C decimal column", width: nil, names: ["g0", "g1", "g2", "b0"]) {
        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(1).probe("b0"); leaf(3).probe("g0").alignmentGuide(.decimal) { _ in 1 }.gridColumnAlignment(.decimal) }
            GridRow { leaf(1); leaf(5).probe("g1").alignmentGuide(.decimal) { _ in 2 } }
            GridRow { leaf(1); leaf(5).probe("g2").alignmentGuide(.decimal) { _ in 3 } }
        }
    }
    run("C center guides, grid alignment", width: nil, names: ["g0", "g1", "g2", "n0"]) {
        Grid(alignment: .center, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(3).probe("g0").alignmentGuide(HorizontalAlignment.center) { _ in 0 }; leaf(1).probe("n0") }
            GridRow { leaf(9).probe("g1"); leaf(1) }
            GridRow { leaf(4).probe("g2").alignmentGuide(HorizontalAlignment.center) { $0.width }; leaf(1) }
        }
    }
    run("C center guides in VStack", width: nil, names: ["g0", "g1", "g2"]) {
        VStack(alignment: .center, spacing: 0) {
            leaf(3).probe("g0").alignmentGuide(HorizontalAlignment.center) { _ in 0 }
            leaf(9).probe("g1")
            leaf(4).probe("g2").alignmentGuide(HorizontalAlignment.center) { $0.width }
        }
    }
    run("C leading guides, column alignment", width: nil, names: ["g0", "g1", "g2", "n0"]) {
        Grid(alignment: .center, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(3).probe("g0").alignmentGuide(.leading) { _ in 0 }.gridColumnAlignment(.leading); leaf(1).probe("n0") }
            GridRow { leaf(5).probe("g1").alignmentGuide(.leading) { _ in 2 }; leaf(1) }
            GridRow { leaf(4).probe("g2").alignmentGuide(.leading) { _ in -1 }; leaf(1) }
        }
    }
    run("C trailing guides", width: nil, names: ["g0", "g1", "g2", "n0"]) {
        Grid(alignment: .trailing, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(3).probe("g0").alignmentGuide(.trailing) { _ in 1 }; leaf(1).probe("n0") }
            GridRow { leaf(9).probe("g1"); leaf(1) }
            GridRow { leaf(4).probe("g2").alignmentGuide(.trailing) { _ in 6 }; leaf(1) }
        }
    }
    run("C leading guides at 30", width: 30, names: ["grid", "g0", "g1", "g2", "n0"]) {
        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(3).probe("g0").alignmentGuide(.leading) { _ in 0 }; leaf(1).probe("n0") }
            GridRow { leaf(5).probe("g1").alignmentGuide(.leading) { _ in 2 }; leaf(1) }
            GridRow { leaf(4).probe("g2").alignmentGuide(.leading) { _ in -1 }; leaf(1) }
        }
        .probe("grid")
    }
    run("C decimal at 30", width: 30, names: ["grid", "g0", "g1", "g2", "n0"]) {
        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(3).probe("g0").alignmentGuide(.decimal) { _ in 1 }.gridColumnAlignment(.decimal); leaf(1).probe("n0") }
            GridRow { leaf(5).probe("g1").alignmentGuide(.decimal) { _ in 2 }; leaf(1) }
            GridRow { leaf(5).probe("g2").alignmentGuide(.decimal) { _ in 3 }; leaf(1) }
        }
        .probe("grid")
    }
    run("C center guide, one row", width: nil, names: ["g0", "g1"]) {
        Grid(alignment: .center, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(3).probe("g0").alignmentGuide(HorizontalAlignment.center) { _ in 0 } }
            GridRow { leaf(9).probe("g1").alignmentGuide(HorizontalAlignment.center) { _ in 2 } }
        }
    }
    run("C row top guides", width: nil, names: ["t0", "t1", "t2"]) {
        Grid(alignment: .topLeading, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow {
                leaf(1, 3).probe("t0")
                leaf(1, 1).probe("t1").alignmentGuide(.top) { _ in -1 }
                leaf(1, 1).probe("t2")
            }
        }
    }
    run("C anchor beats guide", width: nil, names: ["a0", "a1"]) {
        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
            GridRow { leaf(3).probe("a0").alignmentGuide(.leading) { _ in 2 }.gridCellAnchor(.trailing) }
            GridRow { leaf(9).probe("a1") }
        }
    }

    // MARK: D
    for (label, columns) in [
        ("D [flex(min 200), flex] default spacing", [GridItem(.flexible(minimum: 200)), GridItem(.flexible())]),
        ("D [flex(min 200), flex] spacing 0",
         [GridItem(.flexible(minimum: 200), spacing: 0), GridItem(.flexible(), spacing: 0)]),
        ("D [flex, flex(min 200)] spacing 0",
         [GridItem(.flexible(), spacing: 0), GridItem(.flexible(minimum: 200), spacing: 0)]),
        ("D [flex(min 20), flex] spacing 1",
         [GridItem(.flexible(minimum: 20), spacing: 1), GridItem(.flexible(), spacing: 1)]),
        ("D [flex(min 20, max 25), flex] spacing 0",
         [GridItem(.flexible(minimum: 20, maximum: 25), spacing: 0), GridItem(.flexible(), spacing: 0)]),
        ("D [flex(min 40), flex(min 10), flex] spacing 0",
         [GridItem(.flexible(minimum: 40), spacing: 0), GridItem(.flexible(minimum: 10), spacing: 0),
          GridItem(.flexible(), spacing: 0)]),
        ("D [fixed 50, flex(min 20), flex] spacing 0",
         [GridItem(.fixed(50), spacing: 0), GridItem(.flexible(minimum: 20), spacing: 0),
          GridItem(.flexible(), spacing: 0)]),
        ("D [flex(min 20), fixed 50, flex] spacing 0",
         [GridItem(.flexible(minimum: 20), spacing: 0), GridItem(.fixed(50), spacing: 0),
          GridItem(.flexible(), spacing: 0)]),
        ("D [flex(min 60), adaptive(min 30)] spacing 0",
         [GridItem(.flexible(minimum: 60), spacing: 0), GridItem(.adaptive(minimum: 30), spacing: 0)]),
        ("D [adaptive(min 30), flex(min 60)] spacing 0",
         [GridItem(.adaptive(minimum: 30), spacing: 0), GridItem(.flexible(minimum: 60), spacing: 0)]),
        ("D [flex, flex(max 20)] spacing 0",
         [GridItem(.flexible(), spacing: 0), GridItem(.flexible(maximum: 20), spacing: 0)]),
        ("D [adaptive(min 30, max 40)] spacing 0", [GridItem(.adaptive(minimum: 30, maximum: 40), spacing: 0)]),
        ("D [adaptive(min 30, max 40), flex] spacing 0",
         [GridItem(.adaptive(minimum: 30, maximum: 40), spacing: 0), GridItem(.flexible(), spacing: 0)]),
        ("D [adaptive(min 30), adaptive(min 20)] spacing 0",
         [GridItem(.adaptive(minimum: 30), spacing: 0), GridItem(.adaptive(minimum: 20), spacing: 0)]),
        ("D [adaptive(min 30) spacing 8, flex]",
         [GridItem(.adaptive(minimum: 30), spacing: 8), GridItem(.flexible(), spacing: 0)]),
        ("D [flex(max 20), flex(max 30), flex] spacing 0",
         [GridItem(.flexible(maximum: 20), spacing: 0), GridItem(.flexible(maximum: 30), spacing: 0),
          GridItem(.flexible(), spacing: 0)]),
    ] {
        for width: CGFloat in [61, 150, 300, 500] {
            run(label, width: width, names: (0..<8).map { "c\($0)" }) {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(0..<max(8, columns.count), id: \.self) { i in
                        Color.clear.frame(height: 1).probe("c\(i)")
                    }
                }
            }
        }
    }
}
