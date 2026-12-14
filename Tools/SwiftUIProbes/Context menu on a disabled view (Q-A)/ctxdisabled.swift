import AppKit
import SwiftUI

// Whether SwiftUI presents a `.contextMenu` on a view that `.disabled(true)`
// covers, and in what state its items come up (owner question Q-A,
// 2026-12-14), for a plain `Text`, a `Button` and a `VStack` of two texts,
// with the menu (two buttons and a submenu of one) inside the disabled scope
// (`.contextMenu { … }.disabled(true)`) and outside it
// (`.disabled(true).contextMenu { … }`), beside the same view enabled.
//
// Pointer: a secondary click (right mouse down, then up) is sent to the window
// at the view's centre, as `Drags and drops on a disabled view (H-35)` sends
// its presses. A context menu runs AppKit's modal tracking loop, so the probe
// listens for `NSMenu.didBeginTrackingNotification`, prints the menu's items
// (title and `isEnabled`) and cancels the tracking; a timer in the tracking
// run-loop mode cancels anything still open after two seconds, so a menu the
// notification misses cannot hang the probe. Also asked of the view under the
// click directly, without tracking: `-[NSView menuForEvent:]`. (The items'
// `onAppear`, tried first, is no oracle: it fired for every menu but the first
// the run showed.)
//
// Keyboard: SwiftUI's keyboard route to a context menu is the focused view's
// (macOS's Control-Return "Show contextual menu"), so what decides it is
// whether a disabled view can hold the focus at all. Each content is made
// `.focusable()`, a `@FocusState` is set to it, and the probe reads back
// whether the focus took.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 ctxdisabled.swift -o "$TMPDIR/ctxdisabled"
//   "$TMPDIR/ctxdisabled"

@MainActor var log: [String] = []
@MainActor var tracked: [String] = []
@MainActor var openMenus: [NSMenu] = []

enum Scope: String, CaseIterable { case enabled, inside = "disabled inside", outside = "disabled outside" }
enum Kind: String, CaseIterable { case text = "Text", button = "Button", vstack = "VStack" }

@MainActor @ViewBuilder func content(_ kind: Kind) -> some View {
    switch kind {
    case .text: Text("Plain text")
    case .button: Button("Press") { log.append("button action") }
    case .vstack: VStack { Text("One"); Text("Two") }
    }
}

@MainActor @ViewBuilder func items() -> some View {
    Button("Copy") { log.append("Copy ran") }
    Button("Delete") { log.append("Delete ran") }
    Menu("More") { Button("Inner") { log.append("Inner ran") } }
}

extension View {
    @ViewBuilder func scoped(_ scope: Scope) -> some View {
        switch scope {
        case .enabled: contextMenu { items() }
        case .inside: contextMenu { items() }.disabled(true)
        case .outside: disabled(true).contextMenu { items() }
        }
    }
}

@MainActor func pump(_ seconds: Double) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if let event = NSApp.nextEvent(
            matching: .any, until: min(end, Date().addingTimeInterval(0.01)), inMode: .default, dequeue: true)
        {
            NSApp.sendEvent(event)
        }
    }
}

@MainActor func host(_ view: some View) -> (NSWindow, NSHostingView<AnyView>) {
    let size = CGSize(width: 200, height: 120)
    let hosting = NSHostingView(rootView: AnyView(view.frame(width: size.width, height: size.height)))
    hosting.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(
        contentRect: NSRect(origin: CGPoint(x: 200, y: 200), size: size), styleMask: [.titled],
        backing: .buffered, defer: false)
    window.contentView = hosting
    window.makeKeyAndOrderFront(nil)
    hosting.layoutSubtreeIfNeeded()
    pump(0.3)
    return (window, hosting)
}

func describe(_ menu: NSMenu?) -> String {
    guard let menu else { return "no menu" }
    func name(_ item: NSMenuItem) -> String {
        let title = "\(item.title.isEmpty ? "(untitled)" : item.title)\(item.isEnabled ? "" : " [disabled]")"
        guard let submenu = item.submenu else { return title }
        return "\(title) > \(submenu.items.map(name))"
    }
    let items = menu.items.map(name)
    return "menu \(items)"
}

@MainActor func pointer(_ kind: Kind, _ scope: Scope) {
    log = []
    tracked = []
    let (window, hosting) = host(content(kind).scoped(scope))
    let centre = NSPoint(x: hosting.bounds.midX, y: hosting.bounds.midY)
    let location = hosting.convert(centre, to: nil)
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .rightMouseUp ? 0 : 1)!
    }
    let hit = hosting.hitTest(centre)
    let direct = hit?.menu(for: event(.rightMouseDown))
    // A safety net for a menu the notification misses: cancels whatever is
    // tracking, from inside the tracking loop's own run-loop mode.
    let net = Timer(timeInterval: 2, repeats: false) { _ in
        MainActor.assumeIsolated {
            tracked.append("(safety net fired)")
            for menu in openMenus { menu.cancelTrackingWithoutAnimation() }
        }
    }
    RunLoop.main.add(net, forMode: .common)
    RunLoop.main.add(net, forMode: .eventTracking)
    window.sendEvent(event(.rightMouseDown))
    window.sendEvent(event(.rightMouseUp))
    net.invalidate()
    pump(0.3)
    print("\(kind.rawValue), \(scope.rawValue): hit \(hit.map { "\(type(of: $0))" } ?? "nothing"); "
        + "menuForEvent: \(describe(direct)); right click presented: \(tracked.isEmpty ? "nothing" : tracked.joined(separator: ", ")); "
        + "actions \(log)")
    window.orderOut(nil)
}

/// A view whose content is `.focusable()`, and which asks for the focus.
struct FocusCase: View {
    let kind: Kind
    let scope: Scope
    @FocusState private var focused: Bool
    var body: some View {
        content(kind).focusable().focused($focused).scoped(scope)
            .onAppear { focused = true }
            .onChange(of: focused, initial: true) { _, now in focusSeen = now }
    }
}
@MainActor var focusSeen = false

@MainActor func keyboard(_ kind: Kind, _ scope: Scope) {
    focusSeen = false
    let (window, _) = host(FocusCase(kind: kind, scope: scope))
    pump(0.4)
    print("\(kind.rawValue), \(scope.rawValue), focusable, focus asked for: focused \(focusSeen); "
        + "first responder \(window.firstResponder.map { "\(type(of: $0))" } ?? "none")")
    window.orderOut(nil)
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setvbuf(stdout, nil, _IOLBF, 0)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.regular)
            NSApp.finishLaunching()
            NSApp.activate(ignoringOtherApps: true)
            print("macOS", ProcessInfo.processInfo.operatingSystemVersionString)
            NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
            ) { note in
                MainActor.assumeIsolated {
                    guard let menu = note.object as? NSMenu else { return }
                    openMenus.append(menu)
                    // Read once AppKit has validated the items for display.
                    menu.update()
                    tracked.append(describe(menu))
                    RunLoop.main.perform(inModes: [.eventTracking, .common]) {
                        MainActor.assumeIsolated { menu.cancelTrackingWithoutAnimation() }
                    }
                }
            }
            NotificationCenter.default.addObserver(
                forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil
            ) { note in
                MainActor.assumeIsolated { openMenus.removeAll { $0 === note.object as? NSMenu } }
            }
            for kind in Kind.allCases { for scope in Scope.allCases { pointer(kind, scope) } }
            for kind in Kind.allCases { for scope in Scope.allCases { keyboard(kind, scope) } }
            exit(0)
        }
    }
}
