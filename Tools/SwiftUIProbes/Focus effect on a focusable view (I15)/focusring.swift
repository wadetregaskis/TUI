// What SwiftUI draws on macOS for a view made focusable with focusable(), while
// it has the focus: a ring round it, a tint behind it, or nothing.
//
// Each case hosts a 60 x 40 white rectangle, in the middle of a 200 x 140 white
// page, in a titled window placed off screen, gives it the focus through a
// @FocusState, and prints: whether SwiftUI says it is focused, the window's
// first responder, and for the drawn pixels (NSView.cacheDisplay) how many are
// not white inside the rectangle, in a band 6 points wide round it, and
// elsewhere, with the average colour of those in the band.
//
// cacheDisplay draws the view tree into a bitmap; a focus ring AppKit draws
// through NSView's focus-ring methods is drawn by the window's display pass and
// is in the bitmap only if SwiftUI draws it as part of its own content, so the
// probe also prints what the focused AppKit view says of its ring
// (focusRingType, focusRingMaskBounds), the views and layers that were not
// there in the first case, and whether the window is key. It is not: see
// NOTES.md for what that leaves unread.
//
//   swiftc -parse-as-library -target arm64-apple-macos15.0 focusring.swift -o "$TMPDIR/focusring"
//   "$TMPDIR/focusring" | diff focusring.out -
import AppKit
import SwiftUI

@MainActor var keep: [NSWindow] = []
@MainActor var saysFocused: Bool?

@MainActor func spin(_ s: Double = 0.5) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class Model: ObservableObject {
    @Published var wantsFocus = false
}

struct Page<Target: View>: View {
    @ObservedObject var model: Model
    @FocusState private var focused: Bool
    let target: (FocusState<Bool>.Binding) -> Target

    var body: some View {
        let _ = MainActor.assumeIsolated { saysFocused = focused }
        target($focused)
            .frame(width: 200, height: 140)
            .background(Color.white)
            .onChange(of: model.wantsFocus) { _, wants in focused = wants }
    }
}

@MainActor func scan(_ h: NSView) {
    guard let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { print("  no bitmap"); return }
    h.cacheDisplay(in: h.bounds, to: rep)
    let sx = Double(rep.pixelsWide) / Double(h.bounds.width)
    let sy = Double(rep.pixelsHigh) / Double(h.bounds.height)
    // The rectangle: 60 x 40 centred in 200 x 140.
    let inner = CGRect(x: 70, y: 50, width: 60, height: 40)
    let band = inner.insetBy(dx: -6, dy: -6)
    var counts = (inside: 0, band: 0, elsewhere: 0)
    var sum = (r: 0.0, g: 0.0, b: 0.0)
    for py in 0..<rep.pixelsHigh {
        for px in 0..<rep.pixelsWide {
            guard let c = rep.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) else { continue }
            if c.redComponent > 0.97, c.greenComponent > 0.97, c.blueComponent > 0.97 { continue }
            let point = CGPoint(x: (Double(px) + 0.5) / sx, y: (Double(py) + 0.5) / sy)
            if inner.contains(point) {
                counts.inside += 1
            } else if band.contains(point) {
                counts.band += 1
                sum.r += c.redComponent; sum.g += c.greenComponent; sum.b += c.blueComponent
            } else {
                counts.elsewhere += 1
            }
        }
    }
    print("  pixels not white: inside the view \(counts.inside), in the 6-point band round it \(counts.band), elsewhere \(counts.elsewhere)")
    if counts.band > 0 {
        let n = Double(counts.band)
        print(String(format: "  the band's average colour: %.2f %.2f %.2f", sum.r / n, sum.g / n, sum.b / n))
    }
}

/// The views and layers under `view`, one a line: a focus ring SwiftUI draws
/// with a view or a layer of its own shows here, whatever the bitmap holds.
@MainActor func tree(_ view: NSView, _ depth: Int = 0) -> [String] {
    var lines = [String(repeating: " ", count: depth * 2) + "view \(type(of: view)) \(view.frame)"]
    for layer in view.layer?.sublayers ?? [] where layer.delegate == nil {
        lines.append(String(repeating: " ", count: depth * 2 + 2) + "layer \(type(of: layer)) \(layer.frame)")
    }
    for child in view.subviews { lines += tree(child, depth + 1) }
    return lines
}

@MainActor var unfocusedTree: [String] = []

@MainActor func run<V: View>(_ title: String, focus: Bool, _ target: @escaping (FocusState<Bool>.Binding) -> V) {
    saysFocused = nil
    let model = Model()
    let h = NSHostingView(rootView: AnyView(Page(model: model, target: target)))
    let size = CGSize(width: 200, height: 140)
    h.frame = NSRect(origin: .zero, size: size)
    let w = KeyWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.titled],
        backing: .buffered, defer: false)
    w.contentView = h
    w.makeKeyAndOrderFront(nil)
    keep.append(w)
    // A focus ring is drawn in a key window, and a window is key only in the
    // active app. Run from a shell, the probe is not made active by
    // NSApp.activate(ignoringOtherApps:) under either activation policy
    // (tried, 2026-12-27; NOTES.md), so it does not ask: every case below
    // prints "window is key: false".
    spin(0.4)
    if focus { model.wantsFocus = true }
    spin(0.8)
    h.layoutSubtreeIfNeeded()
    h.display()
    print("== \(title)")
    print("  window is key: \(w.isKeyWindow); app is active: \(NSApp.isActive)")
    print("  SwiftUI says focused: \(saysFocused.map { "\($0)" } ?? "unknown")")
    if let responder = w.firstResponder as? NSView, responder !== h, responder !== w.contentView {
        print("  first responder: a \(type(of: responder)), focusRingType \(responder.focusRingType.rawValue) (0 default, 1 none, 2 exterior), focusRingMaskBounds \(responder.focusRingMaskBounds)")
    } else {
        print("  first responder: \(w.firstResponder.map { "\(type(of: $0))" } ?? "none")")
    }
    scan(h)
    // From the window's frame view: AppKit hangs a ring's view or layer where
    // it likes.
    let now = tree(h.superview ?? h)
    if !focus { unfocusedTree = now }
    let added = now.filter { !unfocusedTree.contains($0) }
    print("  views and layers not there unfocused: \(added.isEmpty ? "none" : "")")
    for line in added { print("    \(line.trimmingCharacters(in: .whitespaces))") }
    w.orderOut(nil)
    spin(0.2)
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApp.finishLaunching()
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
            let box = Rectangle().fill(Color.white).frame(width: 60, height: 40)
            run("not focused: focusable()", focus: false) { binding in box.focusable().focused(binding) }
            run("focused: focusable()", focus: true) { binding in box.focusable().focused(binding) }
            run("focused: focusable(true, interactions: .activate)", focus: true) { binding in
                box.focusable(true, interactions: .activate).focused(binding)
            }
            run("focused: focusable(true, interactions: .edit)", focus: true) { binding in
                box.focusable(true, interactions: .edit).focused(binding)
            }
            run("focused: focusable() with focusEffectDisabled()", focus: true) { binding in
                box.focusable().focused(binding).focusEffectDisabled()
            }
            run("focused: a TextField, for comparison", focus: true) { binding in
                TextField("", text: .constant("")).textFieldStyle(.roundedBorder).frame(width: 60).focused(binding)
            }
        }
    }
}
