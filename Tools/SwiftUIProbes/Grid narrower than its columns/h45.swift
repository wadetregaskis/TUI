import SwiftUI
import AppKit

// 2026-11-28 (hunt H-45: SCROLL-5, SCROLL-15): what a squeezed `Grid` deals a
// column that a spanning cell or a full-width child widened, and whether it
// charges a gap beside a column of no width. Top-level code, after `h76.swift`,
// whose helpers it repeats; sizes in points, one point standing for one cell.
// Every text-like leaf is a `Wrap` (as wide as it is offered, up to `natural`,
// and as many lines tall as it takes); a rigid one is a `Color` of a stated
// size. Frames are read in the grid's named space (`whole` is the grid);
// `asked` lists the widths a `Wrap` was offered, in order.
//
//   E. `GridRow { key(3); desc(36).gridCellColumns(2) }` over `GridRow { a(1);
//      b(1); c(1) }` (the hunt's grid): columns [3, 1, 34] at its ideal 40;
//      offered 40, 39, 30, 20, 10. The same with a rigid 36-wide span, with the
//      description as a full-width child (not in a row) wrapping and rigid,
//      and with a span over two columns of 8.
//   F. `GridRow { Wrap(10); Color.clear unsized on both axes; Wrap(10) }`, a
//      column of no width between two of 10, offered its ideal 22, then 21,
//      20 and 15; the same with a 0-wide `Color` that sizes its column; and
//      two phantom columns from a span longer than any row needs.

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

MainActor.assumeIsolated {
    // MARK: E
    let widths: [CGFloat?] = [nil, 40, 39, 30, 20, 10]
    for width in widths {
        run("E wrapping span", width: width, names: ["key", "desc", "a", "b", "c"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow {
                    Wrap(name: "key", natural: 3) {}.probe("key")
                    Wrap(name: "desc", natural: 36) {}.probe("desc").gridCellColumns(2)
                }
                GridRow {
                    Wrap(name: "a", natural: 1) {}.probe("a")
                    Wrap(name: "b", natural: 1) {}.probe("b")
                    Wrap(name: "c", natural: 1) {}.probe("c")
                }
            }
        }
    }
    for width in widths {
        run("E rigid span", width: width, names: ["key", "desc", "a", "b", "c"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow {
                    Wrap(name: "key", natural: 3) {}.probe("key")
                    leaf(36).probe("desc").gridCellColumns(2)
                }
                GridRow {
                    Wrap(name: "a", natural: 1) {}.probe("a")
                    Wrap(name: "b", natural: 1) {}.probe("b")
                    Wrap(name: "c", natural: 1) {}.probe("c")
                }
            }
        }
    }
    for width in widths {
        run("E wrapping full-width child", width: width, names: ["desc", "a", "b", "c"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                Wrap(name: "desc", natural: 36) {}.probe("desc")
                GridRow {
                    Wrap(name: "a", natural: 3) {}.probe("a")
                    Wrap(name: "b", natural: 1) {}.probe("b")
                    Wrap(name: "c", natural: 1) {}.probe("c")
                }
            }
        }
    }
    for width in widths {
        run("E rigid full-width child", width: width, names: ["desc", "a", "b", "c"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                leaf(36).probe("desc")
                GridRow {
                    Wrap(name: "a", natural: 3) {}.probe("a")
                    Wrap(name: "b", natural: 1) {}.probe("b")
                    Wrap(name: "c", natural: 1) {}.probe("c")
                }
            }
        }
    }
    for width in widths {
        run("E span over wrapping columns", width: width, names: ["key", "desc", "a", "b", "c"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow {
                    Wrap(name: "key", natural: 3) {}.probe("key")
                    Wrap(name: "desc", natural: 36) {}.probe("desc").gridCellColumns(2)
                }
                GridRow {
                    Wrap(name: "a", natural: 1) {}.probe("a")
                    Wrap(name: "b", natural: 8) {}.probe("b")
                    Wrap(name: "c", natural: 8) {}.probe("c")
                }
            }
        }
    }

    // MARK: F
    for width: CGFloat? in [nil, 22, 21, 20, 15] {
        run("F unsized clear column", width: width, names: ["l", "m", "r"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow {
                    Wrap(name: "l", natural: 10) {}.probe("l")
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]).probe("m")
                    Wrap(name: "r", natural: 10) {}.probe("r")
                }
            }
        }
    }
    for width: CGFloat? in [nil, 22, 21, 20, 15] {
        run("F zero-width column", width: width, names: ["l", "m", "r"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow {
                    Wrap(name: "l", natural: 10) {}.probe("l")
                    leaf(0).probe("m")
                    Wrap(name: "r", natural: 10) {}.probe("r")
                }
            }
        }
    }
    for width: CGFloat? in [nil, 24, 23, 21, 15] {
        run("F phantom columns", width: width, names: ["l", "r", "s"]) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow {
                    Wrap(name: "l", natural: 10) {}.probe("l")
                    Wrap(name: "r", natural: 10) {}.probe("r")
                }
                GridRow { leaf(2).probe("s").gridCellColumns(4) }
            }
        }
    }
}
