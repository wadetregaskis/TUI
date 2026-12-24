// Does showing a Slider or a Stepper write a value outside its range back to its binding? Prints every write.
import AppKit
import SwiftUI

@MainActor final class Model: ObservableObject {
    @Published var range: ClosedRange<Double> = 0...0.1
    var slider = 95.0, nan = Double.nan, stepper = 12, writes: [String] = []
    func bind<V>(_ name: String, _ path: ReferenceWritableKeyPath<Model, V>) -> Binding<V> {
        Binding(get: { self[keyPath: path] }, set: { self.writes.append("\(name) = \($0)"); self[keyPath: path] = $0; self.objectWillChange.send() })
    }
}
struct Page: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack {
            Slider(value: model.bind("slider", \.slider), in: model.range)
            Slider(value: model.bind("stepped", \.slider), in: model.range, step: 0.05)
            Slider(value: model.bind("nan", \.nan), in: 0...1)
            Stepper("Count", value: model.bind("stepper", \.stepper), in: 1...10)
        }.frame(width: 300)
    }
}
@MainActor func sliders(in view: NSView) -> [NSView] { ([view] + view.subviews.flatMap { sliders(in: $0) }).filter { $0 is NSSlider || $0 is NSStepper } }
MainActor.assumeIsolated {
    let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
    let model = Model(), host = NSHostingView(rootView: Page(model: model))
    let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 320, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host; window.orderBack(nil)
    func run(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
    run(0.5); print("shown:", model.writes, "slider", model.slider, "stepper", model.stepper)
    model.range = 0...200; run(0.5); print("range widened:", model.writes, "slider", model.slider)
    for control in sliders(in: host) {
        if let s = control as? NSSlider { print("NSSlider", s.minValue, s.maxValue, "draws", s.doubleValue) }
        if let s = control as? NSStepper { print("NSStepper", s.minValue, s.maxValue, "holds", s.doubleValue) }
    }
    if let up = sliders(in: host).compactMap({ $0 as? NSStepper }).first {
        up.performClick(nil); run(0.2); print("stepper clicked:", model.writes, model.stepper)
    }
    window.close()
}
