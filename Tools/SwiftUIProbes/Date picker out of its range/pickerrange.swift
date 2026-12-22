// A date picker out of its range (2026-12-22). Whether SwiftUI's DatePicker,
// given `in: earliest...` and a date a day before `earliest`, writes a date
// inside the range back to its binding when it is only shown.
//
// A @main program built alone with -parse-as-library. With no argument the
// view is hosted in an NSHostingView that is in no window, which is what
// pickerrange.out records; with the argument `window` it is in a borderless
// window placed off screen, never made key and never activated (not recorded).
import AppKit
import SwiftUI

@MainActor final class Model: ObservableObject {
    @Published var due: Date
    var writes = 0
    init(due: Date) { self.due = due }
}

struct Picker: View {
    @ObservedObject var model: Model
    let earliest: Date
    var body: some View {
        DatePicker(
            "Due", selection: Binding(get: { model.due }, set: { model.writes += 1; model.due = $0 }),
            in: earliest...)
            .frame(width: 300, height: 40)
    }
}

@MainActor var keep: [AnyObject] = []
@MainActor func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setvbuf(stdout, nil, _IOLBF, 0)
            let inWindow = CommandLine.arguments.contains("window")
            NSApplication.shared.setActivationPolicy(.accessory)
            print(inWindow ? "hosted in a borderless window off screen" : "hosted in no window")
            print("=== a DatePicker in: earliest... whose date is a day before earliest")
            let earliest = Date()
            let model = Model(due: earliest.addingTimeInterval(-86_400))
            let hosting = NSHostingView(rootView: Picker(model: model, earliest: earliest))
            hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 60)
            keep.append(hosting)
            if inWindow {
                let window = NSWindow(
                    contentRect: NSRect(x: -4000, y: -4000, width: 320, height: 60), styleMask: [.borderless],
                    backing: .buffered, defer: false)
                window.contentView = hosting
                window.orderFrontRegardless()
                keep.append(window)
            } else {
                hosting.layoutSubtreeIfNeeded()
            }
            spin(1.5)
            print(String(format: "  writes = %d, due is %+.0f s from earliest", model.writes, model.due.timeIntervalSince(earliest)))
        }
    }
}
