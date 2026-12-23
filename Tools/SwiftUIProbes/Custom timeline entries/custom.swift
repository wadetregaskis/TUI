// Custom timeline entries (2026-12-23). How SwiftUI follows a TimelineSchedule
// of the app's own whose entries count from the date it is asked from: when it
// asks for them, and which date the content is handed at each evaluation. A
// has the same schedule throughout; B's gets other offsets at 2.4 s. What the
// content reads changes at 0.6 and 1.7 s, between two entries.
//
// Built with `swiftc -swift-version 5 custom.swift`. It puts a small
// borderless window on screen, never activates, and ends after six seconds.
import SwiftUI
import AppKit
setvbuf(stdout, nil, _IONBF, 0)
let t0 = Date()
func rel(_ d: Date) -> String { String(format: "%.2f", d.timeIntervalSince(t0)) }
struct Countdown: TimelineSchedule {
    var name: String
    var offsets: [Double]
    func entries(from start: Date, mode: Mode) -> [Date] {
        print(rel(Date()), name, "ENTRIES from", rel(start)); return offsets.map { start.addingTimeInterval($0) }
    }
}
@Observable final class M { var n = 0; var offsets: [Double] = [0, 1, 3] }
struct Page: View {
    let m: M
    var body: some View {
        VStack {
            TimelineView(Countdown(name: "A", offsets: [0, 1, 3])) { t in
                let _ = print(rel(Date()), "A draws", rel(t.date), "n", m.n); Text("\(m.n)")
            }
            TimelineView(Countdown(name: "B", offsets: m.offsets)) { t in
                let _ = print(rel(Date()), "B draws", rel(t.date)); Text("b")
            }
        }.frame(width: 60, height: 40)
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let m = M()
let w = NSWindow(contentRect: NSRect(x: 5, y: 5, width: 60, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
w.contentView = NSHostingView(rootView: Page(m: m)); w.orderFrontRegardless()
for (d, f) in [(0.5, { m.n = 1 }), (1.6, { m.n = 2 }), (2.2, { m.offsets = [0, 0.5, 1] })] as [(Double, () -> Void)] {
    DispatchQueue.main.asyncAfter(deadline: .now() + d) { print(rel(Date()), "CHANGE"); MainActor.assumeIsolated { f() } }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 6) { exit(0) }
app.run()
