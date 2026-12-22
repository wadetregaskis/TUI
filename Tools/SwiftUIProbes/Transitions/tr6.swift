import SwiftUI
import AppKit

// TRANSITIONS, round 6 (GlassEffectIDTests, 2026-12-22): how long a view that
// leaves by a removal that does nothing is still drawn, sampled every 0.25 s
// under a 1 s linear animation, with tr1's harness. GREEN stands below it.
//  T25 .identity; T26 .asymmetric(insertion: .opacity, removal: .identity);
//  T27 .identity.combined(with: .identity); T28 .identity.animation(.linear(duration: 2));
//  T29 IdentityTransition() given as a Transition;
//  T30 AsymmetricTransition(insertion: .opacity, removal: .identity), the same;
//  T31 a Transition of the app's own whose body returns the content alone;
//  T32 .offset(x: 0, y: 0); T33 .opacity, to compare;
//  T34 .identity in a ZStack, a clear view in its place;
//  T35 T26 inserted under 2 s, then removed 0.5 s in; T36 .identity, the same.

@MainActor var keep: [NSWindow] = []
@MainActor func host<V: View>(_ v: V, size: CGSize = CGSize(width: 400, height: 300)) -> NSHostingView<V> {
    let h = NSHostingView(rootView: v)
    h.frame = NSRect(origin: .zero, size: size)
    let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    w.contentView = h
    w.orderFrontRegardless()
    keep.append(w)
    h.layoutSubtreeIfNeeded()
    return h
}
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@MainActor func closeAll() {
    for w in keep { w.contentView = nil; w.close() }
    keep = []
    spin(0.1)
}

/// Every coloured layer, at its presentation frame in the hosting view.
@MainActor func sample(_ h: NSView) -> String {
    guard let root = h.layer else { return "no layer" }
    var found: [String] = []
    func walk(_ layer: CALayer, inherited: Float) {
        let shown = layer.presentation() ?? layer
        let alpha = inherited * shown.opacity
        if let colour = shown.backgroundColor, let rgb = NSColor(cgColor: colour)?.usingColorSpace(.sRGB), alpha > 0.001 {
            let r = rgb.redComponent, g = rgb.greenComponent, b = rgb.blueComponent
            let name: String
            if r > 0.9 && g < 0.3 && b < 0.3 { name = "RED" }
            else if r < 0.3 && g > 0.6 && b < 0.4 { name = "GREEN" }
            else if r < 0.2 && g < 0.6 && b > 0.9 { name = "BLUE" }
            else if r > 0.9 && g > 0.7 && b < 0.2 { name = "YELLOW" }
            else if r > 0.9 && g > 0.4 && g < 0.7 && b < 0.2 { name = "ORANGE" }
            else if r > 0.5 && g < 0.4 && b > 0.5 { name = "PURPLE" }
            else { name = String(format: "rgb(%.2f,%.2f,%.2f)", r, g, b) }
            let f = shown.convert(shown.bounds, to: root.presentation() ?? root)
            found.append("\(name)@(\(Int(f.minX.rounded())),\(Int(f.minY.rounded())) \(Int(f.width.rounded()))x\(Int(f.height.rounded())))" + (alpha < 0.999 ? String(format: " a%.2f", alpha) : ""))
        }
        for sub in layer.sublayers ?? [] { walk(sub, inherited: alpha) }
    }
    walk(root, inherited: 1)
    return found.joined(separator: "  ")
}

@Observable final class Model { var flag = false; var sel = 0; var rows = [0, 2] }

struct Host<Content: View>: View {
    let model: Model
    let content: (Model) -> Content
    var body: some View {
        content(model).frame(width: 400, height: 300, alignment: .topLeading)
    }
}

struct Plain: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View { content }
}

@MainActor func remove<C: View>(_ title: String, arriving: Bool = false, @ViewBuilder _ c: @escaping (Model) -> C) {
    let model = Model()
    model.flag = !arriving
    let h = host(Host(model: model, content: c))
    spin()
    print("\(title)")
    if arriving {
        withAnimation(.linear(duration: 2)) { model.flag = true }
        spin(0.5)
    }
    print("  before: \(sample(h))")
    let start = Date()
    withAnimation(.linear(duration: 1)) { model.flag = false }
    for step in 0...10 {
        let t = Double(step) * 0.25
        RunLoop.main.run(until: start.addingTimeInterval(t))
        print(String(format: "  t=%.2f: ", t) + sample(h))
    }
    closeAll()
}

@main
struct TR6 {
    @MainActor static func column<R: View>(_ m: Model, @ViewBuilder _ red: () -> R) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if m.flag { red() }
            Color.green.frame(width: 10, height: 10)
        }
    }

    @MainActor static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let red = Color.red.frame(width: 200, height: 100)
        let cases: [(String, AnyTransition)] = [
            ("T25 .identity", .identity),
            ("T26 .asymmetric(insertion: .opacity, removal: .identity)", .asymmetric(insertion: .opacity, removal: .identity)),
            ("T27 .identity.combined(with: .identity)", .identity.combined(with: .identity)),
            ("T28 .identity.animation(.linear(duration: 2))", .identity.animation(.linear(duration: 2))),
        ]
        for (name, transition) in cases { remove(name) { m in column(m) { red.transition(transition) } } }
        remove("T29 IdentityTransition()") { m in column(m) { red.transition(IdentityTransition()) } }
        remove("T30 AsymmetricTransition(insertion: .opacity, removal: .identity)") { m in
            column(m) { red.transition(AsymmetricTransition(insertion: .opacity, removal: .identity)) }
        }
        remove("T31 a body that returns the content") { m in column(m) { red.transition(Plain()) } }
        remove("T32 .offset(x: 0, y: 0)") { m in column(m) { red.transition(.offset(x: 0, y: 0)) } }
        remove("T33 .opacity") { m in column(m) { red.transition(.opacity) } }
        remove("T34 .identity in a ZStack") { m in
            ZStack(alignment: .topLeading) {
                if m.flag { red.transition(.identity) } else { Color.clear.frame(width: 200, height: 100) }
                Color.green.frame(width: 10, height: 10)
            }
        }
        remove("T35 .asymmetric(insertion: .opacity, removal: .identity), a quarter in", arriving: true) { m in
            column(m) { red.transition(.asymmetric(insertion: .opacity, removal: .identity)) }
        }
        remove("T36 .identity, a quarter in", arriving: true) { m in column(m) { red.transition(.identity) } }
        NSApp.terminate(nil)
    }
}
