// Split view sizes across launches (SPLIT-SIZES, 2026-12-09). Does SwiftUI on
// macOS keep where the reader left a split view's dividers, and an inspector's
// width, from one launch of the app to the next?
//
// For each of HSplitView, VSplitView, a two-column NavigationSplitView, a view
// with an inspector, and a NavigationSplitView with an inspector, hosted in an
// NSHostingController in a window placed off-screen, the probe finds the
// NSSplitViews SwiftUI made and prints, for each: its class, its autosaveName
// (an NSSplitView with one saves its subviews' frames to the user defaults, as
// "NSSplitView Subview Frames <name>", and reads them back when it gets the
// name), what it encodes as restorable state, and its panes' extents.
//
// Run 1 (`splitsizes move`) moves each split's first divider 37 points from
// where it started, lets the run loop turn, and lists the user defaults keys
// that mention a split view; run 2 (`splitsizes`) is a fresh launch that prints
// where the panes start. A split whose panes start where run 1 left them
// restores its sizes across launches without the system's window restoration
// (which an unbundled program run from a shell does not get).
//
// A @main program, built alone with -parse-as-library; macOS 15, a window
// placed off-screen. Run as `splitsizes move` and then `splitsizes` (the pair
// and the `defaults read` after them are splitsizes.out).
//
// Result (macOS 15.8.3, Xcode 26.3's SDK, 2026-12-09): every split SwiftUI
// made is a plain NSSplitView whose delegate is an NSSplitViewController of
// SwiftUI's (SplitViewController, NavigationSplitViewController). None has an
// autosave name; neither the split views nor their controllers encode any
// restorable state or name any restorable key path; nothing is written to the
// user defaults; and the second launch starts every split where the first
// one did, not where it was moved to. So SwiftUI keeps no split view's sizes,
// nor an inspector's width, across launches by any of AppKit's own means.
// (What SwiftUI's own scene restoration might keep in a bundled app with
// window restoration on is not measured here: it was not reachable from an
// unbundled program.)
import AppKit
import SwiftUI

struct Pane: View {
    let name: String
    var body: some View { Text(name).frame(maxWidth: .infinity, maxHeight: .infinity) }
}

@MainActor let cases: [(String, AnyView)] = [
    ("HSplitView", AnyView(HSplitView { Pane(name: "a"); Pane(name: "b") })),
    ("VSplitView", AnyView(VSplitView { Pane(name: "a"); Pane(name: "b") })),
    ("NavigationSplitView", AnyView(NavigationSplitView { Pane(name: "sidebar") } detail: { Pane(name: "detail") })),
    ("inspector", AnyView(Pane(name: "content").inspector(isPresented: .constant(true)) { Pane(name: "inspector") })),
    (
        "NavigationSplitView+inspector",
        AnyView(
            NavigationSplitView { Pane(name: "sidebar") } detail: {
                Pane(name: "detail").inspector(isPresented: .constant(true)) { Pane(name: "inspector") }
            })
    ),
]

@MainActor func splitViews(in view: NSView) -> [NSSplitView] {
    ((view as? NSSplitView).map { [$0] } ?? []) + view.subviews.flatMap(splitViews(in:))
}

@MainActor func extents(_ split: NSSplitView) -> [Int] {
    split.arrangedSubviews.map { Int(split.isVertical ? $0.frame.width : $0.frame.height) }
}

@MainActor func restorableKeys(_ object: NSResponder) -> [String] {
    let archiver = NSKeyedArchiver(requiringSecureCoding: false)
    object.encodeRestorableState(with: archiver)
    archiver.finishEncoding()
    guard
        let plist = try? PropertyListSerialization.propertyList(from: archiver.encodedData, format: nil)
            as? [String: Any],
        let objects = plist["$objects"] as? [Any], objects.count > 1, let root = objects[1] as? [String: Any]
    else { return [] }
    return root.keys.filter { $0 != "$class" }.sorted()
}

/// The view controllers under `controller`, itself first.
@MainActor func controllers(under controller: NSViewController) -> [NSViewController] {
    [controller] + controller.children.flatMap(controllers(under:))
}

@MainActor func spin(_ seconds: Double) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

@main
struct Probe {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let move = CommandLine.arguments.dropFirst().first == "move"
        print("run: \(move ? "1 (move)" : "2 (fresh launch)")")
        var windows: [NSWindow] = []
        for (name, view) in cases {
            let window = NSWindow(
                contentRect: NSRect(x: -10_000, y: -10_000, width: 900, height: 600),
                styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.identifier = NSUserInterfaceItemIdentifier("probe-\(name)")
            window.contentViewController = NSHostingController(rootView: view)
            window.setFrame(NSRect(x: -10_000, y: -10_000, width: 900, height: 600), display: true)
            window.orderFrontRegardless()
            windows.append(window)
            spin(0.5)
            let splits = splitViews(in: window.contentView!)
            print("\(name): \(splits.count) split view(s)")
            for controller in controllers(under: window.contentViewController!) {
                let split = (controller as? NSSplitViewController).map { " autosaveName=\($0.splitView.autosaveName.map { "\"\($0)\"" } ?? "nil")" } ?? ""
                print("  controller \(type(of: controller))\(split) restorable=\(restorableKeys(controller))")
            }
            for (index, split) in splits.enumerated() {
                print(
                    "  [\(index)] \(type(of: split)) delegate=\(split.delegate.map { "\(type(of: $0))" } ?? "nil") vertical=\(split.isVertical)"
                        + " autosaveName=\(split.autosaveName.map { "\"\($0)\"" } ?? "nil")"
                        + " restorable=\(restorableKeys(split)) extents=\(extents(split))")
                if let controller = split.delegate as? NSSplitViewController {
                    print(
                        "      its controller's restorable=\(restorableKeys(controller))"
                            + " keyPaths=\(type(of: controller).restorableStateKeyPaths)"
                            + " items' collapsed=\(controller.splitViewItems.map(\.isCollapsed))")
                }
                guard move, split.arrangedSubviews.count > 1 else { continue }
                let first = split.arrangedSubviews[0].frame
                let at = (split.isVertical ? first.maxX : first.maxY) + 37
                split.setPosition(at, ofDividerAt: 0)
                split.adjustSubviews()
                spin(0.3)
                print("      moved: extents=\(extents(split))")
            }
        }
        spin(0.5)
        let keys = UserDefaults.standard.dictionaryRepresentation().keys.filter {
            $0.localizedCaseInsensitiveContains("split") || $0.localizedCaseInsensitiveContains("inspector")
        }
        print("defaults keys naming a split or an inspector: \(keys.sorted())")
        for key in keys.sorted() { print("  \(key) = \(UserDefaults.standard.object(forKey: key)!)") }
        UserDefaults.standard.synchronize()
        _ = windows
    }
}
