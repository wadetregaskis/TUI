// Whether a tab of a tab view keeps its `@State` while another tab is shown,
// and whether each tab's scroll view keeps a scroll position of its own: in a
// `Settings` scene's window, whose `TabView` macOS draws as a toolbar of tabs,
// and in an ordinary window's `TabView` (Q-D, 2026-12-14).
//
// Each tab, A and B, holds a `@State` token taken when its state is made (a
// new token is state made afresh), a counter the probe bumps, and a
// `ScrollView` of 60 rows whose offset `onScrollGeometryChange` reports. The
// probe scrolls the tab shown by its `NSScrollView`'s clip view, as the wheel
// does, and switches tabs as a click does: the Settings window's toolbar item
// sends its action; the window's tab view is switched through its selection,
// as its segmented control writes it. `HOST=settings` opens the Settings
// window with `openSettings`, closes it and opens it again at the end;
// `HOST=window` uses the tab view in the app's window. The tabs are `Tab`s,
// or with `TABS=tabItem` views with `.tabItem` and `.tag`, the older
// spelling Apple's Settings example uses. It quits by itself.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 settingstabs.swift -o "$TMPDIR/settingstabs"
//   for t in Tab tabItem; do for h in settings window; do TABS=$t HOST=$h "$TMPDIR/settingstabs"; done; done
import AppKit
import SwiftUI

/// What each tab saw last, readable from outside the views.
@MainActor enum Seen {
    static var nextToken = 0
    static var token: [String: Int] = [:]
    static var count: [String: Int] = [:]
    static var offset: [String: CGFloat] = [:]
    static var appeared: [String: Int] = [:]
    static var bump: [String: () -> Void] = [:]
    static var select: (String) -> Void = { _ in }
    static var openSettings: () -> Void = {}

    static func newToken() -> Int {
        nextToken += 1
        return nextToken
    }
}

struct TabPane: View {
    let name: String
    @State private var token = Seen.newToken()
    @State private var count = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Text("Tab \(name), token \(token), count \(count)")
                ForEach(0..<60, id: \.self) { Text("\(name) row \($0)").frame(height: 20) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 400, height: 300)
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, now in
            Seen.offset[name] = now
        }
        .onAppear {
            Seen.appeared[name, default: 0] += 1
            Seen.token[name] = token
            Seen.count[name] = count
            let binding = $count
            Seen.bump[name] = { binding.wrappedValue += 1 }
        }
        .onChange(of: count) { _, now in Seen.count[name] = now }
    }
}

struct Tabs: View {
    @State private var selection = "A"

    var body: some View {
        Group {
            if ProcessInfo.processInfo.environment["TABS"] == "tabItem" {
                TabView(selection: $selection) {
                    TabPane(name: "A").tabItem { Label("A", systemImage: "a.circle") }.tag("A")
                    TabPane(name: "B").tabItem { Label("B", systemImage: "b.circle") }.tag("B")
                }
            } else {
                TabView(selection: $selection) {
                    Tab("A", systemImage: "a.circle", value: "A") { TabPane(name: "A") }
                    Tab("B", systemImage: "b.circle", value: "B") { TabPane(name: "B") }
                }
            }
        }
        .onAppear {
            let binding = $selection
            Seen.select = { binding.wrappedValue = $0 }
        }
    }
}

struct Main: View {
    let host: String
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if host == "window" { Tabs() } else { Text("Main window") }
        }
        .frame(minWidth: 500, minHeight: 400)
        .onAppear {
            let open = openSettings
            Seen.openSettings = { open() }
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

@main
struct SettingsTabsProbe: App {
    private let host = ProcessInfo.processInfo.environment["HOST"] ?? "settings"

    init() {
        let host = host
        Steps.after(3) { Steps.start(host) }
    }

    var body: some Scene {
        WindowGroup { Main(host: host) }
        Settings { Tabs() }
    }
}

@MainActor enum Steps {
    static var mainWindow: NSWindow?
    static var host = "settings"

    /// The window the tabs are in.
    static var window: NSWindow? {
        if host == "window" { return mainWindow }
        return NSApp.windows.first { $0 !== mainWindow && $0.isVisible && $0.toolbar != nil }
    }

    static func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { work() } }
    }

    static func all<T: NSView>(_: T.Type, in window: NSWindow?) -> [T] {
        var found: [T] = []
        func walk(_ view: NSView) {
            if let view = view as? T { found.append(view) }
            view.subviews.forEach(walk)
        }
        if let frame = window?.contentView?.superview { walk(frame) }
        return found
    }

    /// The scroll view on screen: the shown tab's.
    static var shownScrollView: NSScrollView? {
        all(NSScrollView.self, in: window).first {
            !$0.isHiddenOrHasHiddenAncestor && $0.visibleRect.height > 0 && $0.documentView != nil
        }
    }

    static func report(_ moment: String) {
        func tab(_ name: String) -> String {
            let offset = Seen.offset[name].map { String(format: "%.0f", $0) } ?? "-"
            return "\(name): token \(Seen.token[name] ?? 0), count \(Seen.count[name] ?? 0), "
                + "offset \(offset), appeared \(Seen.appeared[name] ?? 0)"
        }
        let shown = shownScrollView.map { String(format: "%.0f", $0.contentView.bounds.origin.y) } ?? "none"
        let scrollViews = all(NSScrollView.self, in: window).count
        print(
            "\(moment): \(tab("A")); \(tab("B")); scroll view on screen at \(shown); "
                + "scroll views in the window \(scrollViews)")
    }

    /// Scrolls the scroll view on screen to `y`, as the wheel does.
    static func scroll(to y: CGFloat) {
        guard let scrollView = shownScrollView else {
            print("  (no scroll view on screen)")
            return
        }
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Shows tab `name`, as a click on it does.
    static func select(_ name: String) {
        if host == "settings" {
            let items = window?.toolbar?.items ?? []
            guard let item = items.first(where: { $0.label == name }), let action = item.action else {
                print("  (no toolbar item \(name) among \(items.map(\.label)))")
                return
            }
            NSApp.sendAction(action, to: item.target, from: item)
        } else {
            Seen.select(name)
        }
    }

    static func closeAndReopen() {
        window?.performClose(nil)
        after(0.6) { Seen.openSettings() }
    }

    static func start(_ host: String) {
        self.host = host
        mainWindow = NSApp.windows.first { $0.isVisible }
        print("host: \(host); tabs: \(ProcessInfo.processInfo.environment["TABS"] ?? "Tab"); app active: \(NSApp.isActive)")
        if host == "settings" { Seen.openSettings() }
        after(1) {
            print(
                "tab window: \(window.map { "\"\($0.title)\"" } ?? "none"); toolbar items: "
                    + "\(window?.toolbar?.items.map(\.label) ?? [])")
            var steps: [(String, @MainActor () -> Void)] = [
                ("A shown", {}),
                ("A's count bumped twice, A scrolled to 400", {
                    Seen.bump["A"]?()
                    Seen.bump["A"]?()
                    scroll(to: 400)
                }),
                ("B selected", { select("B") }),
                ("B's count bumped, B scrolled to 150", {
                    Seen.bump["B"]?()
                    scroll(to: 150)
                }),
                ("A selected again", { select("A") }),
                ("B selected again", { select("B") }),
                ("A selected a third time", { select("A") }),
            ]
            if host == "settings" {
                steps.append(("Settings closed and opened again", { closeAndReopen() }))
            }
            run(steps, 0)
        }
    }

    static func run(_ steps: [(String, @MainActor () -> Void)], _ index: Int) {
        guard index < steps.count else {
            NSApp.terminate(nil)
            return
        }
        let (moment, action) = steps[index]
        action()
        after(index == steps.count - 1 && host == "settings" ? 1.6 : 0.8) {
            report(moment)
            run(steps, index + 1)
        }
    }
}
