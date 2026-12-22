// Explicit timeline entries (2026-12-22). Which of its dates SwiftUI hands a
// TimelineView(.explicit(dates)) as `context.date` at its first evaluation,
// for dates that are all ahead, that start now, that are partly behind and
// that are all behind, one to four of them.
//
// A @main program built alone with -parse-as-library. With no argument the
// view is hosted in an NSHostingView that is in no window, where SwiftUI
// evaluates the content once and never again: that is what explicit.out
// records, so it says where a timeline STARTS and nothing of how it moves on.
// With the argument `window` the view is in a borderless window placed off
// screen, never made key and never activated, and each case runs for 4.6 s so
// the later evaluations are printed too; that run has not been recorded.
import AppKit
import SwiftUI

@MainActor enum Seen {
    static var start = Date()
    static var lines: [String] = []
    static func note(_ date: Date, base: Date) {
        let at = Date().timeIntervalSince(start)
        lines.append(String(format: "at +%.1f s date = t%+.1f", at, date.timeIntervalSince(base)))
    }
}

struct Timeline: View {
    let base: Date
    let offsets: [TimeInterval]
    var body: some View {
        TimelineView(.explicit(offsets.map { base.addingTimeInterval($0) })) { context in
            let date = context.date
            let _ = MainActor.assumeIsolated { Seen.note(date, base: base) }
            Text("\(date.timeIntervalSince(base))")
        }
        .frame(width: 200, height: 40)
    }
}

@MainActor var keep: [AnyObject] = []
@MainActor func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

@MainActor func host<V: View>(_ view: V, inWindow: Bool) {
    let hosting = NSHostingView(rootView: view)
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
}

@MainActor func timeline(_ title: String, _ offsets: [TimeInterval], inWindow: Bool) {
    print("=== \(title): dates at t\(offsets.map { String(format: "%+.1f", $0) }.joined(separator: ", t"))")
    Seen.lines = []
    let base = Date()
    Seen.start = base
    host(Timeline(base: base, offsets: offsets), inWindow: inWindow)
    spin(inWindow ? 4.6 : 0.6)
    for line in Seen.lines { print("  \(line)") }
    for case let window as NSWindow in keep { window.orderOut(nil) }
    keep = []
    spin(0.2)
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setvbuf(stdout, nil, _IOLBF, 0)
            let inWindow = CommandLine.arguments.contains("window")
            NSApplication.shared.setActivationPolicy(.accessory)
            print(inWindow ? "hosted in a borderless window off screen" : "hosted in no window")
            timeline("A wholly ahead", [1, 2, 3], inWindow: inWindow)
            timeline("B starts now", [0, 1, 2], inWindow: inWindow)
            timeline("C one past, two ahead", [-2, 1, 2], inWindow: inWindow)
            timeline("D two past, one ahead", [-2, -1, 1.5], inWindow: inWindow)
            timeline("E wholly past", [-3, -2, -1], inWindow: inWindow)
            timeline("F two dates, one past and one ahead", [-1, 1.5], inWindow: inWindow)
            timeline("G two dates, both past", [-600, -300], inWindow: inWindow)
            timeline("H four dates, all past", [-4, -3, -2, -1], inWindow: inWindow)
            timeline("I one date, past", [-5], inWindow: inWindow)
            timeline("J one date, ahead", [5], inWindow: inWindow)
        }
    }
}
