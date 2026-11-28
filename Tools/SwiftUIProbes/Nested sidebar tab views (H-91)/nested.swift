// What a `.sidebarAdaptable` TabView nested in a tab of another TabView draws
// of the outer one's toolbar and sidebar accessories (H-91): whether the
// outer's `.toolbar` items stay in the window's toolbar while the inner one is
// shown, and whether the inner one's sidebar draws the outer's
// `tabViewSidebarHeader`, `…Footer` and `…BottomBar` as its own.
//
// A SwiftUI app with one WindowGroup, as an app's window is (a window toolbar
// is the scene's). Each case is drawn in turn; a second after it is, the probe
// prints each marker drawn in the window (the upper-case words, each a `Text`
// over an AppKit view that locates it), how many times it is drawn, and where:
// `toolbar` for one in the window's toolbar, else its x from the window's left
// edge. A marker counts as drawn when its view is in the window and neither it
// nor an ancestor is hidden. SwiftUI's accessibility tree cannot be read
// instead: with no assistive client attached, its hosting views report no
// children.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 nested.swift -o "$TMPDIR/nested"
//   "$TMPDIR/nested" | diff nested.out -
//
// Not measurable on macOS: `.contentToolbar(for: .tabViewSidebar)` (the
// placement is iOS 18.4 and visionOS 2.4 only) and `tabViewBottomAccessory`
// (iOS 26 only). Both are unavailable in the macOS 26.2 SDK.
import AppKit
import SwiftUI

@MainActor @Observable final class Current {
    static let shared = Current()
    var index = 0
}

/// A case: what it is called and the window's content.
struct Case {
    let name: String
    let view: AnyView
}

/// A sidebar tab view of two tabs, the first's content `content`.
struct Inner<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        TabView {
            Tab("Ione", systemImage: "star") { content }
            Tab("Itwo", systemImage: "star") { Marker("ITWOBODY") }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

/// The views that locate the markers, weakly held.
@MainActor enum Located {
    static let views = NSHashTable<LocatorView>.weakObjects()
}

final class LocatorView: NSView {
    var marker = ""
}

/// An AppKit view behind a marker, so the probe can tell where it is drawn.
struct Locator: NSViewRepresentable {
    let marker: String
    func makeNSView(context: Context) -> LocatorView {
        let view = LocatorView()
        view.marker = marker
        Located.views.add(view)
        return view
    }
    func updateNSView(_ view: LocatorView, context: Context) { view.marker = marker }
}

/// A marker: its word, located.
struct Marker: View {
    let name: String
    init(_ name: String) { self.name = name }
    var body: some View { Text(name).background(Locator(marker: name)) }
}

let cases: [Case] = [
    // Window toolbar: the outer tab view's `.toolbar`, the inner one's content's own.
    Case(
        name: "1 toolbar: outer automatic TabView .toolbar{OUTER}; inner tab content .toolbar{INNER}",
        view: AnyView(
            TabView {
                Tab("Oone", systemImage: "circle") {
                    Inner { Marker("IBODY").toolbar { ToolbarItem { Marker("INNER") } } }
                }
                Tab("Otwo", systemImage: "circle") { Marker("OTWOBODY") }
            }
            .toolbar { ToolbarItem { Marker("OUTER") } })),
    Case(
        name: "2 toolbar: outer tab content (the inner TabView) .toolbar{OUTER}; inner tab content .toolbar{INNER}",
        view: AnyView(
            TabView {
                Tab("Oone", systemImage: "circle") {
                    Inner { Marker("IBODY").toolbar { ToolbarItem { Marker("INNER") } } }
                        .toolbar { ToolbarItem { Marker("OUTER") } }
                }
                Tab("Otwo", systemImage: "circle") { Marker("OTWOBODY") }
            })),
    Case(
        name: "3 toolbar: outer sidebarAdaptable TabView .toolbar{OUTER}; inner tab content .toolbar{INNER}",
        view: AnyView(
            TabView {
                Tab("Oone", systemImage: "circle") {
                    Inner { Marker("IBODY").toolbar { ToolbarItem { Marker("INNER") } } }
                }
                Tab("Otwo", systemImage: "circle") { Marker("OTWOBODY") }
            }
            .tabViewStyle(.sidebarAdaptable)
            .toolbar { ToolbarItem { Marker("OUTER") } })),
    // Sidebar accessories.
    Case(
        name: "4 control: inner sidebarAdaptable with INNERHEAD/INNERFOOT/INNERBAR, outer automatic with none",
        view: AnyView(
            TabView {
                Tab("Oone", systemImage: "circle") {
                    Inner { Marker("IBODY") }
                        .tabViewSidebarHeader { Marker("INNERHEAD") }
                        .tabViewSidebarFooter { Marker("INNERFOOT") }
                        .tabViewSidebarBottomBar { Marker("INNERBAR") }
                }
                Tab("Otwo", systemImage: "circle") { Marker("OTWOBODY") }
            })),
    Case(
        name: "5 accessories: outer sidebarAdaptable with OUTERHEAD/OUTERFOOT/OUTERBAR; inner sidebarAdaptable with none",
        view: AnyView(
            TabView {
                Tab("Oone", systemImage: "circle") { Inner { Marker("IBODY") } }
                Tab("Otwo", systemImage: "circle") { Marker("OTWOBODY") }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tabViewSidebarHeader { Marker("OUTERHEAD") }
            .tabViewSidebarFooter { Marker("OUTERFOOT") }
            .tabViewSidebarBottomBar { Marker("OUTERBAR") })),
    Case(
        name: "6 accessories: outer sidebarAdaptable with OUTER*; inner sidebarAdaptable with INNER*",
        view: AnyView(
            TabView {
                Tab("Oone", systemImage: "circle") {
                    Inner { Marker("IBODY") }
                        .tabViewSidebarHeader { Marker("INNERHEAD") }
                        .tabViewSidebarFooter { Marker("INNERFOOT") }
                        .tabViewSidebarBottomBar { Marker("INNERBAR") }
                }
                Tab("Otwo", systemImage: "circle") { Marker("OTWOBODY") }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tabViewSidebarHeader { Marker("OUTERHEAD") }
            .tabViewSidebarFooter { Marker("OUTERFOOT") }
            .tabViewSidebarBottomBar { Marker("OUTERBAR") })),
    Case(
        name: "7 accessories: outer automatic (no sidebar) with OUTER*; inner sidebarAdaptable with none",
        view: AnyView(
            TabView {
                Tab("Oone", systemImage: "circle") { Inner { Marker("IBODY") } }
                Tab("Otwo", systemImage: "circle") { Marker("OTWOBODY") }
            }
            .tabViewSidebarHeader { Marker("OUTERHEAD") }
            .tabViewSidebarFooter { Marker("OUTERFOOT") }
            .tabViewSidebarBottomBar { Marker("OUTERBAR") })),
    Case(
        name: "8 accessories: outer sidebarAdaptable with OUTER*; inner sidebarAdaptable with INNERHEAD alone",
        view: AnyView(
            TabView {
                Tab("Oone", systemImage: "circle") {
                    Inner { Marker("IBODY") }
                        .tabViewSidebarHeader { Marker("INNERHEAD") }
                }
                Tab("Otwo", systemImage: "circle") { Marker("OTWOBODY") }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tabViewSidebarHeader { Marker("OUTERHEAD") }
            .tabViewSidebarFooter { Marker("OUTERFOOT") }
            .tabViewSidebarBottomBar { Marker("OUTERBAR") })),
    Case(
        name: "9 accessories: outer sidebarAdaptable with OUTER*; its second tab selected (no nested tab view)",
        view: AnyView(
            TabView(selection: .constant(2)) {
                Tab("Oone", systemImage: "circle", value: 1) { Inner { Marker("IBODY") } }
                Tab("Otwo", systemImage: "circle", value: 2) { Marker("OTWOBODY") }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tabViewSidebarHeader { Marker("OUTERHEAD") }
            .tabViewSidebarFooter { Marker("OUTERFOOT") }
            .tabViewSidebarBottomBar { Marker("OUTERBAR") })),
]

struct Root: View {
    @State private var current = Current.shared
    var body: some View {
        cases[current.index].view
            .id(current.index)
            .frame(width: 1000, height: 500)
    }
}

@main
struct NestedSidebarProbe: App {
    init() {
        Steps.after(1.5) { Steps.next() }
    }

    var body: some Scene {
        WindowGroup { Root() }
    }
}

@MainActor enum Steps {
    static var window: NSWindow? { NSApp.windows.first { $0.isVisible && $0.contentView != nil } }

    static func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { work() } }
    }

    /// Whether `view` is in the window's toolbar.
    static func inToolbar(_ view: NSView) -> Bool {
        var ancestor = view.superview
        while let current = ancestor {
            if String(describing: type(of: current)) == "NSToolbarView" { return true }
            ancestor = current.superview
        }
        return false
    }

    static func report() {
        print("== \(cases[Current.shared.index].name)")
        guard let window else {
            print("no window")
            return
        }
        var places: [String: [String]] = [:]
        for view in Located.views.allObjects
        where view.window === window && !view.isHiddenOrHasHiddenAncestor && view.bounds.width > 0 {
            let x = Int(view.convert(view.bounds, to: nil).minX.rounded())
            places[view.marker, default: []].append(inToolbar(view) ? "toolbar" : "x=\(x)")
        }
        print("toolbar items: \(window.toolbar?.items.count ?? 0)")
        for marker in places.keys.sorted() {
            let at = places[marker]!.sorted()
            print("  \(marker) x\(at.count): \(at.joined(separator: ", "))")
        }
    }

    static func next() {
        report()
        guard Current.shared.index + 1 < cases.count else {
            NSApp.terminate(nil)
            return
        }
        Current.shared.index += 1
        after(1.0) { next() }
    }
}
