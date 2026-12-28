// Collapsing a split's pane by its divider (SPLIT-COLLAPSE, 2026-12-28). Does
// SwiftUI on macOS collapse a pane whose divider is dragged well past the
// pane's minimum, for an HSplitView, a VSplitView, a NavigationSplitView's
// sidebar and an inspector? Are `isPresented` and `columnVisibility` written?
// How far past is it, does dragging back in the same gesture undo it, and how
// big is the pane when the app shows it again?
//
// Each case is hosted in an NSHostingController in a window placed off-screen.
// The drag is AppKit's own: the probe sends the split a mouse-down and posts
// the drags and the release to its own app's queue, which NSSplitView's
// tracking loop reads. No person, pointer or accessibility access is needed.
// Every stop prints the panes' extents, which are collapsed, and what the
// bindings were written so far.
//
// A @main program, built alone with -parse-as-library -swift-version 5.
//
// Result (macOS 15.8.5, Xcode's Swift 6.2.4, 2026-12-28; splitcollapse.out):
// - HSplitView, VSplitView: no pane collapses. One with no frame goes down to
//   nothing; one with a minimum stops there however far the drag goes.
// - NavigationSplitView's sidebar and an inspector (minimum 200): held at the
//   minimum until the divider leaves about 100, half of it, then collapsed,
//   writing `.detailOnly` or `false` at that moment, not on release. Dragged
//   back over the same place in the same gesture they open, writing `.all` or
//   `true`.
// - Shown again by the app, each has the size it had before the drag, also
//   where the same drag had widened it first.
// - An inspector whose content says `interactiveDismissDisabled()` has
//   `canCollapse` false and stops at its minimum.
// - A `.frame(minWidth:)` on the view the inspector is on stops the divider
//   there; that view never collapses.
import AppKit
import SwiftUI

struct Pane: View {
    let name: String
    var body: some View { Text(name).frame(maxWidth: .infinity, maxHeight: .infinity) }
}

/// A view that follows `log`, so a write through its bindings reaches SwiftUI as
/// an app's own state would.
struct Following: View {
    let log: Log
    let make: (Log) -> AnyView
    var body: some View {
        let _ = (log.inspectorShown, log.columns)
        make(log)
    }
}

/// What the views under test write through their bindings.
@MainActor @Observable final class Log {
    var inspectorShown = true
    var columns = NavigationSplitViewVisibility.all
    var writes: [String] = []
    var inspector: Binding<Bool> {
        Binding(get: { self.inspectorShown }, set: { self.inspectorShown = $0; self.writes.append("isPresented=\($0)") })
    }
    var visibility: Binding<NavigationSplitViewVisibility> {
        Binding(get: { self.columns }, set: { self.columns = $0; self.writes.append("columnVisibility=\($0 == .detailOnly ? "detailOnly" : $0 == .all ? "all" : "\($0)")") })
    }
}

@MainActor func splitViews(in view: NSView) -> [NSSplitView] {
    ((view as? NSSplitView).map { [$0] } ?? []) + view.subviews.flatMap(splitViews(in:))
}

@MainActor func describe(_ split: NSSplitView) -> String {
    let extents = split.arrangedSubviews.map { Int(split.isVertical ? $0.frame.width : $0.frame.height) }
    let hidden = split.arrangedSubviews.map { split.isSubviewCollapsed($0) }
    return "extents=\(extents) collapsed=\(hidden)"
}

@MainActor func spin(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

/// Presses on the first divider and drags it to each of `stops` (distances
/// along the split from its leading or top edge), then lets go, through
/// AppKit's own tracking: the drags and the release wait in the app's queue,
/// and the press is sent to the window. Prints the panes at every stop.
@MainActor func drag(_ split: NSSplitView, in window: NSWindow, to stops: [CGFloat], log: Log) {
    let first = split.arrangedSubviews[0].frame
    let start = (split.isVertical ? first.maxX : first.maxY) + split.dividerThickness / 2
    func event(_ type: NSEvent.EventType, at along: CGFloat) -> NSEvent {
        let local = split.isVertical
            ? NSPoint(x: along, y: split.bounds.midY) : NSPoint(x: split.bounds.midX, y: along)
        return NSEvent.mouseEvent(
            with: type, location: split.convert(local, to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
    }
    let app = NSApplication.shared
    // One stop's drag every 0.25 s, from a timer that runs in the tracking
    // loop's mode too, so the panes can be read between them.
    var remaining = stops
    var last = start
    let timer = Timer(timeInterval: 0.25, repeats: true) { timer in
        MainActor.assumeIsolated {
            if last != start { print("      at \(Int(last)): \(describe(split)) writes=\(log.writes)") }
            guard !remaining.isEmpty else {
                app.postEvent(event(.leftMouseUp, at: last), atStart: false)
                timer.invalidate()
                return
            }
            // In steps, as a hand moves.
            let next = remaining.removeFirst()
            for step in 1...8 {
                app.postEvent(event(.leftMouseDragged, at: last + (next - last) * CGFloat(step) / 8), atStart: false)
            }
            last = next
        }
    }
    RunLoop.main.add(timer, forMode: .common)
    RunLoop.main.add(timer, forMode: .eventTracking)
    let down = event(.leftMouseDown, at: start)
    let hit = window.contentView?.superview?.hitTest(down.locationInWindow)
    print("      press at \(Int(start)) on \(hit.map { "\(type(of: $0))" } ?? "nil")")
    split.mouseDown(with: down)
    while timer.isValid { spin(0.1) }
    spin(0.6)
    while let stray = app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) { _ = stray }
    print("      let go: \(describe(split)) writes=\(log.writes)")
}

@main
struct Probe {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        // Each case: its name, its view, and the stops of each drag, as
        // fractions of the split's extent.
        let cases: [(String, (Log) -> AnyView, [[CGFloat]])] = [
            ("HSplitView, no frames", { _ in AnyView(HSplitView { Pane(name: "a"); Pane(name: "b") }) },
             [[0.02, 0.0], [0.98, 1.0]]),
            ("HSplitView, minWidth 200 each", { _ in
                AnyView(HSplitView { Pane(name: "a").frame(minWidth: 200); Pane(name: "b").frame(minWidth: 200) })
            }, [[0.2, 0.1, 0.0], [0.8, 0.9, 1.0]]),
            ("VSplitView, minHeight 150 each", { _ in
                AnyView(VSplitView { Pane(name: "a").frame(minHeight: 150); Pane(name: "b").frame(minHeight: 150) })
            }, [[0.2, 0.1, 0.0], [0.8, 0.9, 1.0]]),
            ("NavigationSplitView, sidebar min 200", { log in
                AnyView(NavigationSplitView(columnVisibility: log.visibility) {
                    Pane(name: "sidebar").navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 400)
                } detail: { Pane(name: "detail") })
            }, [[0.2, 0.15, 0.1, 0.05, 0.0, 0.05, 0.1, 0.15, 0.25], [0.1, 0.0]]),
            ("inspector min 200 ideal 300", { log in
                AnyView(Pane(name: "content").inspector(isPresented: log.inspector) {
                    Pane(name: "inspector").inspectorColumnWidth(min: 200, ideal: 300, max: 500)
                })
            }, [[0.8, 0.85, 0.9, 0.95, 1.0, 0.95, 0.9, 0.85, 0.7], [0.9, 1.0], [0.1, 0.0]]),
            ("inspector min 200, content minWidth 300", { log in
                AnyView(Pane(name: "content").frame(minWidth: 300).inspector(isPresented: log.inspector) {
                    Pane(name: "inspector").inspectorColumnWidth(min: 200, ideal: 300)
                })
            }, [[0.4, 0.2, 0.0]]),
            ("inspector, no width named", { log in
                AnyView(Pane(name: "content").inspector(isPresented: log.inspector) { Pane(name: "inspector") })
            }, [[0.8, 0.85, 0.9, 1.0]]),
            ("inspector min 200, interactiveDismissDisabled", { log in
                AnyView(Pane(name: "content").inspector(isPresented: log.inspector) {
                    Pane(name: "inspector").inspectorColumnWidth(min: 200, ideal: 300).interactiveDismissDisabled()
                })
            }, [[0.8, 0.9, 1.0]]),
            ("inspector min 200, widened first", { log in
                AnyView(Pane(name: "content").inspector(isPresented: log.inspector) {
                    Pane(name: "inspector").inspectorColumnWidth(min: 200, ideal: 300, max: 500)
                })
            }, [[0.6], [0.6, 1.0]]),
        ]
        for (name, make, drags) in cases {
            print(name)
            for stops in drags {
                let log = Log()
                let window = NSWindow(
                    contentRect: NSRect(x: -10_000, y: -10_000, width: 1000, height: 600),
                    styleMask: [.titled, .resizable], backing: .buffered, defer: false)
                window.contentViewController = NSHostingController(rootView: Following(log: log, make: make))
                window.setFrame(NSRect(x: -10_000, y: -10_000, width: 1000, height: 600), display: true)
                window.orderFrontRegardless()
                spin(0.6)
                guard let split = splitViews(in: window.contentView!).first else {
                    print("  no NSSplitView")
                    continue
                }
                let items = (split.delegate as? NSSplitViewController)?.splitViewItems ?? []
                print("  start: \(describe(split))")
                print("  items: " + items.map {
                    "[behavior=\($0.behavior.rawValue) canCollapse=\($0.canCollapse) min=\(Int($0.minimumThickness)) max=\(Int($0.maximumThickness))]"
                }.joined(separator: " "))
                let extent = split.isVertical ? split.bounds.width : split.bounds.height
                drag(split, in: window, to: stops.map { $0 * extent }, log: log)
                if !log.inspectorShown || log.columns == .detailOnly {
                    log.inspectorShown = true
                    log.columns = .all
                    spin(0.8)
                    print("      shown again by the app: \(describe(split))")
                }
                window.orderOut(nil)
            }
        }
    }
}
