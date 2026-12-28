// What SwiftUI does with a custom Layout's subviews that the layout's
// placeSubviews(in:proposal:subviews:cache:) (a) never places, and (b) places
// in an order other than the subviews' own.
//
// Each case is hosted in an NSHostingView in a borderless window off screen.
// Printed per case: the frame each subview was given, in the hosting view's
// space (read by a GeometryReader behind the subview), the layout's own
// bounds, the size the layout was asked for by each unplaced subview's
// sizeThatFits (none: the probe's layouts measure only what they place), and
// the colour of the drawn pixel at points of interest, named by its dominant
// channel.
//
//   swiftc -parse-as-library -target arm64-apple-macos15.0 layoutplace.swift -o "$TMPDIR/layoutplace"
//   "$TMPDIR/layoutplace" | diff layoutplace.out -
import AppKit
import SwiftUI

@MainActor var keep: [NSWindow] = []
@MainActor var frames: [String: CGRect] = [:]
@MainActor var boundsSeen: [String: CGRect] = [:]
@MainActor var proposals: [String: ProposedViewSize] = [:]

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

func r(_ rect: CGRect) -> String {
    String(format: "x=%g y=%g w=%g h=%g", rect.minX, rect.minY, rect.width, rect.height)
}

/// A colour that records the frame it was given, under `name`.
struct Swatch: View {
    let name: String
    let color: Color

    var body: some View {
        color.background(
            GeometryReader { geometry in
                let frame = geometry.frame(in: .named("host"))
                let _ = MainActor.assumeIsolated { frames[name] = frame }
                Color.clear
            })
    }
}

/// Which subviews a layout places, and in what order; each at
/// `origin + index * step`, top-leading, with the size `sizes` gives it
/// (`nil`: an unspecified proposal).
struct Placing: Layout {
    let name: String
    let order: [Int]
    var step = CGSize(width: 20, height: 20)
    var proposal: ProposedViewSize = .unspecified
    /// The layout's own size; `nil` takes all it is offered.
    var fixed: CGSize?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        MainActor.assumeIsolated { proposals[name] = proposal }
        return fixed ?? proposal.replacingUnspecifiedDimensions(by: CGSize(width: 200, height: 120))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        MainActor.assumeIsolated { boundsSeen[name] = bounds }
        for index in order where subviews.indices.contains(index) {
            subviews[index].place(
                at: CGPoint(
                    x: bounds.minX + CGFloat(index) * step.width, y: bounds.minY + CGFloat(index) * step.height),
                anchor: .topLeading, proposal: self.proposal)
        }
    }
}

@MainActor func pixel(_ rep: NSBitmapImageRep, _ h: NSView, _ point: CGPoint) -> String {
    let sx = Double(rep.pixelsWide) / Double(h.bounds.width)
    let sy = Double(rep.pixelsHigh) / Double(h.bounds.height)
    guard let c = rep.colorAt(x: Int(point.x * sx), y: Int(point.y * sy))?.usingColorSpace(.sRGB) else { return "none" }
    let (red, green, blue) = (c.redComponent, c.greenComponent, c.blueComponent)
    if red > 0.9, green > 0.9, blue > 0.9 { return "white" }
    if red > 0.6, green < 0.4, blue < 0.4 { return "red" }
    if green > 0.5, red < 0.4, blue < 0.4 { return "green" }
    if blue > 0.6, red < 0.4, green < 0.4 { return "blue" }
    return String(format: "(%.2f %.2f %.2f)", red, green, blue)
}

/// Hosts `view` in a 300 × 200 white page, the layout inset by (40, 30), and
/// prints the frames of `names` and the pixels at `points` (in the page).
@MainActor func run<V: View>(_ title: String, layout: String, names: [String], points: [(String, CGPoint)], _ view: V) {
    frames = [:]
    boundsSeen = [:]
    proposals = [:]
    let page = view
        .padding(.leading, 40).padding(.top, 30)
        .frame(width: 300, height: 200, alignment: .topLeading)
        .background(Color.white)
        .coordinateSpace(name: "host")
    let h = host(page, size: CGSize(width: 300, height: 200))
    spin()
    h.layoutSubtreeIfNeeded()
    print("== \(title)")
    print("  layout bounds: \(boundsSeen[layout].map(r) ?? "placeSubviews not called")")
    if let p = proposals[layout] {
        print("  layout was last proposed: w=\(p.width.map { "\($0)" } ?? "nil") h=\(p.height.map { "\($0)" } ?? "nil")")
    }
    for name in names { print("  \(name): \(frames[name].map(r) ?? "no frame (its body never ran)")") }
    guard let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { print("  no bitmap"); return }
    h.cacheDisplay(in: h.bounds, to: rep)
    for (label, point) in points { print("  pixel \(label) (\(Int(point.x)), \(Int(point.y))): \(pixel(rep, h, point))") }
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
            let red = Swatch(name: "red", color: Color(red: 1, green: 0, blue: 0))
            let green = Swatch(name: "green", color: Color(red: 0, green: 0.8, blue: 0))
            let blue = Swatch(name: "blue", color: Color(red: 0, green: 0, blue: 1))

            // The page offers the layout 260 × 170 at (40, 30). A layout that takes all of it has its centre
            // at (170, 115); one fixed at 200 × 120 at (140, 90).
            // --- (a) a subview the layout never places ---
            run(
                "unplaced: red 40x20 placed at the bounds' origin, blue 60x30 never placed",
                layout: "a1", names: ["red", "blue"],
                points: [("red's place", CGPoint(x: 50, y: 35)), ("bounds' centre", CGPoint(x: 170, y: 115)),
                    ("blue if at the origin beside red", CGPoint(x: 95, y: 55))],
                Placing(name: "a1", order: [0]) {
                    red.frame(width: 40, height: 20)
                    blue.frame(width: 60, height: 30)
                })
            run(
                "unplaced: no subview placed at all (red 80x10, blue 60x30)",
                layout: "a2", names: ["red", "blue"],
                points: [("bounds' centre, in both", CGPoint(x: 170, y: 115)), ("left of centre, in red only", CGPoint(x: 135, y: 115)),
                    ("above centre, in blue only", CGPoint(x: 170, y: 104)), ("bounds' origin", CGPoint(x: 45, y: 35))],
                Placing(name: "a2", order: []) {
                    red.frame(width: 80, height: 10)
                    blue.frame(width: 60, height: 30)
                })
            run(
                "unplaced: a flexible subview (a bare Color), never placed, beside red 40x20 placed; the layout takes all it is offered",
                layout: "a3", names: ["red", "blue"],
                points: [("bounds' centre", CGPoint(x: 170, y: 115)), ("near bounds' far corner", CGPoint(x: 295, y: 195)),
                    ("red's place", CGPoint(x: 50, y: 35))],
                Placing(name: "a3", order: [0]) {
                    red.frame(width: 40, height: 20)
                    blue
                })
            run(
                "unplaced: a flexible subview never placed, in a layout fixed at 200x120 and offered 260x170",
                layout: "a5", names: ["red", "blue"],
                points: [("bounds' centre", CGPoint(x: 140, y: 90)), ("past the bounds, in the offer", CGPoint(x: 270, y: 180)),
                    ("red's place", CGPoint(x: 50, y: 35))],
                Placing(name: "a5", order: [0], fixed: CGSize(width: 200, height: 120)) {
                    red.frame(width: 40, height: 20)
                    blue
                })
            run(
                "unplaced: a subview wider than the bounds (blue 280x40) never placed, in a layout fixed at 200x120",
                layout: "a6", names: ["red", "blue"],
                points: [("bounds' centre", CGPoint(x: 140, y: 90)), ("left of the bounds", CGPoint(x: 20, y: 90)),
                    ("right of the bounds", CGPoint(x: 260, y: 90))],
                Placing(name: "a6", order: [0], fixed: CGSize(width: 200, height: 120)) {
                    red.frame(width: 40, height: 20)
                    blue.frame(width: 280, height: 40)
                })
            run(
                "unplaced: a Text never placed, beside red 40x20 placed",
                layout: "a4", names: ["red", "text"],
                points: [("bounds' centre", CGPoint(x: 170, y: 115))],
                Placing(name: "a4", order: [0]) {
                    red.frame(width: 40, height: 20)
                    Text("unplaced").background(
                        GeometryReader { geometry in
                            let frame = geometry.frame(in: .named("host"))
                            let _ = MainActor.assumeIsolated { frames["text"] = frame }
                            Color.clear
                        })
                })

            // --- (b) overlapping subviews, placed in and out of subview order ---
            // Three 80 × 60 colours at (0,0), (20,20), (40,40) of the bounds: red, green, blue in subview
            // order. (95, 85) in the page is inside all three; (65, 55) inside red and green; (45, 35) red only.
            let points = [
                ("in all three", CGPoint(x: 95, y: 85)), ("in red and green", CGPoint(x: 65, y: 55)),
                ("in green and blue", CGPoint(x: 130, y: 100)), ("in red only", CGPoint(x: 45, y: 35)),
            ]
            for (title, order) in [("in subview order 0,1,2", [0, 1, 2]), ("in reverse 2,1,0", [2, 1, 0]), ("as 1,2,0", [1, 2, 0])] {
                run(
                    "order: place called \(title)", layout: "b", names: ["red", "green", "blue"], points: points,
                    Placing(name: "b", order: order, proposal: ProposedViewSize(width: 80, height: 60)) {
                        red
                        green
                        blue
                    })
            }
            run(
                "order: placed in reverse, with .zIndex(1) on red", layout: "b", names: ["red", "green", "blue"],
                points: points,
                Placing(name: "b", order: [2, 1, 0], proposal: ProposedViewSize(width: 80, height: 60)) {
                    red.zIndex(1)
                    green
                    blue
                })
        }
    }
}
