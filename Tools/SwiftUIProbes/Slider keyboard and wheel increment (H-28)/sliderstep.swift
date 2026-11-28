import AppKit
import SwiftUI

// CTRLS-4 (hunt 2026-11-20, H-28): how far does one Right arrow, one Left
// arrow and one scroll-wheel notch move macOS SwiftUI's step-less
// `Slider(value:in:)`? Is it an absolute amount, a fraction of the range, or
// does it depend on the slider's width?
//
// Each case hosts one `Slider(value: $v, in: range)` at a given width in a key
// window, starts the value at the middle of its range, makes the slider's
// `NSSlider` the first responder and sends it, through the window as the
// keyboard would (`NSWindow.sendEvent`), a Right arrow, then a Left arrow; then
// a one-line scroll-wheel event over the slider (a `CGEvent`, as a mouse wheel
// notch sends). It prints the value the binding saw after each.
//
//   swiftc -parse-as-library sliderstep.swift -o /tmp/ss && /tmp/ss

final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

final class Model: ObservableObject {
    @Published var value: Double
    init(_ value: Double) { self.value = value }
}

struct Probe: View {
    @ObservedObject var model: Model
    let range: ClosedRange<Double>
    var body: some View { Slider(value: $model.value, in: range).labelsHidden() }
}

@MainActor func sliders(_ v: NSView) -> [NSSlider] {
    var out: [NSSlider] = []
    if let s = v as? NSSlider { out.append(s) }
    for c in v.subviews { out += sliders(c) }
    return out
}

@MainActor func arrow(_ window: NSWindow, right: Bool) {
    let scalar = right ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey
    let chars = String(Character(UnicodeScalar(UInt32(scalar))!))
    for type in [NSEvent.EventType.keyDown, .keyUp] {
        let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: [.numericPad, .function],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: chars, charactersIgnoringModifiers: chars, isARepeat: false,
            keyCode: right ? 124 : 123)!
        window.sendEvent(event)
    }
}

@MainActor func wheel(_ window: NSWindow, _ slider: NSSlider, lines: Int32) {
    let rect = slider.convert(slider.bounds, to: nil)
    let local = NSPoint(x: rect.midX, y: rect.midY)
    let screen = window.convertPoint(toScreen: local)
    let flipped = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
    guard let cg = CGEvent(
        scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)
    else { return print("    (no wheel event)") }
    cg.location = flipped
    guard let event = NSEvent(cgEvent: cg) else { return print("    (no NSEvent)") }
    slider.scrollWheel(with: event)
}

@MainActor func run(range: ClosedRange<Double>, width: CGFloat) {
    let start = (range.lowerBound + range.upperBound) / 2
    let model = Model(start)
    let hosting = NSHostingView(rootView: Probe(model: model, range: range).frame(width: width))
    let window = KeyWindow(
        contentRect: NSRect(x: 100, y: 100, width: width + 40, height: 60), styleMask: [.titled],
        backing: .buffered, defer: false)
    window.contentView = hosting
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    spin()
    guard let slider = sliders(hosting).first else { return print("in: \(range) width \(width): no NSSlider") }
    let madeFirst = window.makeFirstResponder(slider)
    spin()
    var line = "in: \(range) width \(Int(width)) (first responder \(madeFirst)) start \(model.value)"
    arrow(window, right: true); spin()
    line += " | Right \(model.value)"
    arrow(window, right: false); spin()
    line += " | Left \(model.value)"
    let beforeWheel = model.value
    wheel(window, slider, lines: -1); spin()
    line += " | wheel -1 \(model.value) (delta \(model.value - beforeWheel))"
    line += " | NSSlider continuous \(slider.isContinuous) ticks \(slider.numberOfTickMarks)"
    line += " altIncrement \(slider.altIncrementValue) min \(slider.minValue) max \(slider.maxValue)"
    print(line)
    window.orderOut(nil)
}

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.regular)
        for (range, width) in [
            (0.0...100.0, 200.0), (0.0...100.0, 400.0), (0.0...1.0, 200.0),
            (0.0...255.0, 200.0), (-1.0...1.0, 200.0), (20.0...20_000.0, 200.0),
        ] {
            run(range: range, width: width)
        }
    }
}
