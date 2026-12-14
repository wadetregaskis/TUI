// What a view inside `.hidden()` still does besides presenting a sheet (owner
// question Q-B, 2026-12-14; that a sheet still presents is recorded in the
// maintainers' notes): whether its `.help` tooltip would show under the
// pointer, whether its `.toolbar` item, `.navigationTitle` and a preference
// value it writes still reach the window, whether `.onAppear` and `.task` run,
// and whether a `.keyboardShortcut` on a hidden Button fires.
//
// A SwiftUI app with one WindowGroup, as an app's window is. `MODE` picks the
// arrangement of the subject, a Button carrying every one of those modifiers:
// `shown` (no `.hidden()`), `hidden` (the modifiers, then `.hidden()`: a hidden
// subtree, the usual case) or `hiddenFirst` (`.hidden()`, then the
// modifiers). A visible `Text` with help of its own stands above it, as the
// tooltip's control. It reports and quits by itself. The app activates itself
// once its window appears, as one opened from the Dock is active.
//
// Tooltip: the pointer cannot be synthesised for AppKit's tooltip timer, which
// follows the real cursor (mouse-moved events sent to the window showed no
// tooltip even for the visible control), so the probe asks the question
// AppKit asks on a hover instead: the hosting view's dynamic tooltip manager
// (SwiftUI's `TooltipBridge.DynamicTooltipManager`, which `NSHostingView`
// returns from the private `-_dynamicToolTipManager`) is sent
// `-dynamicToolTipStringAtPoint:trackingRect:` at the view's centre, and the
// string it answers is the tooltip AppKit would show there.
// Shortcut: Command-K is sent to the application as the keyboard delivers it.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 hiddeneffects.swift -o "$TMPDIR/hiddeneffects"
//   for m in shown hidden hiddenFirst; do MODE=$m "$TMPDIR/hiddeneffects"; done
//
// Not an argument: AppKit reads one as a document to open, and a WindowGroup
// then opens no window.
import AppKit
import ObjectiveC
import SwiftUI

@MainActor enum Seen {
    static var log: [String] = []
    static var preference: [String] = []
    static var frames: [String: CGRect] = [:]
}

struct ProbeKey: PreferenceKey {
    static let defaultValue: [String] = []
    static func reduce(value: inout [String], nextValue: () -> [String]) { value += nextValue() }
}

/// Where a view was laid out, in the hosting view's coordinates.
struct FrameReader: View {
    let name: String
    var body: some View {
        GeometryReader { proxy in
            Color.clear.onAppear { Seen.frames[name] = proxy.frame(in: .global) }
        }
    }
}

extension View {
    func decorated() -> some View {
        keyboardShortcut("k", modifiers: .command)
            .help("Subject help")
            .toolbar { ToolbarItem { Button("Subject tool") { Seen.log.append("toolbar action") } } }
            .navigationTitle("Subject title")
            .preference(key: ProbeKey.self, value: ["subject"])
            .onAppear { Seen.log.append("onAppear") }
            .task { Seen.log.append("task") }
    }
}

struct Probe: View {
    let mode: String

    var body: some View {
        VStack(spacing: 0) {
            Text("Visible").help("Visible help")
                .frame(width: 200, height: 60)
                .background(FrameReader(name: "visible"))
            subject
                .frame(width: 200, height: 60)
                .background(FrameReader(name: "subject"))
            Spacer()
        }
        .frame(width: 400, height: 300)
        .onPreferenceChange(ProbeKey.self) { value in MainActor.assumeIsolated { Seen.preference = value } }
        .onAppear {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @ViewBuilder var subject: some View {
        let button = Button("Subject") { Seen.log.append("shortcut action") }
        switch mode {
        case "hidden": button.decorated().hidden()
        case "hiddenFirst": button.hidden().decorated()
        default: button.decorated()
        }
    }
}

@main
struct HiddenEffectsProbe: App {
    private let mode = ProcessInfo.processInfo.environment["MODE"] ?? "shown"

    init() {
        Steps.after(3) { Steps.run() }
    }

    var body: some Scene {
        WindowGroup { Probe(mode: mode) }
    }
}

@MainActor enum Steps {
    static var window: NSWindow? { NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible) }

    static func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { work() } }
    }

    /// The hosting view: the content view, or the first hosting view in it.
    static func hosting() -> NSView? {
        func find(_ view: NSView) -> NSView? {
            if view.responds(to: NSSelectorFromString("_dynamicToolTipManager")),
                String(describing: type(of: view)).hasPrefix("NSHostingView")
            {
                return view
            }
            for subview in view.subviews { if let found = find(subview) { return found } }
            return nil
        }
        return window?.contentView.flatMap(find)
    }

    /// The toolbar's items: identifier, label and the view that draws it.
    static func toolbarItems() -> [String] {
        (window?.toolbar?.items ?? []).map { item in
            let identifier = item.itemIdentifier.rawValue
            // SwiftUI names its own items by a UUID; say so rather than print one.
            let name = UUID(uuidString: identifier) != nil ? "(a UUID)" : identifier
            guard let view = item.view else { return "\(name) label \"\(item.label)\", no view" }
            return "\(name) label \"\(item.label)\" view \(type(of: view)), "
                + "\(Int(view.frame.width))×\(Int(view.frame.height)), hidden \(view.isHiddenOrHasHiddenAncestor)"
        }
    }

    /// The tooltip AppKit would show with the pointer resting on `name`'s centre.
    static func tooltip(at name: String) -> String {
        guard let hosting = hosting(), let frame = Seen.frames[name] else { return "no hosting view or frame" }
        let point = NSPoint(x: frame.midX, y: hosting.isFlipped ? frame.midY : hosting.bounds.height - frame.midY)
        guard let manager = hosting.perform(NSSelectorFromString("_dynamicToolTipManager"))?.takeUnretainedValue()
        else { return "no tooltip manager" }
        let selector = NSSelectorFromString("dynamicToolTipStringAtPoint:trackingRect:")
        guard let method = class_getInstanceMethod(object_getClass(manager), selector) else {
            return "manager answers no tooltip query"
        }
        typealias Query = @convention(c) (AnyObject, Selector, NSPoint, UnsafeMutablePointer<NSRect>) -> AnyObject?
        let query = unsafeBitCast(method_getImplementation(method), to: Query.self)
        var rect = NSRect.zero
        guard let answer = query(manager, selector, point, &rect) else { return "none" }
        let text = (answer as? NSAttributedString)?.string ?? (answer as? String) ?? "\(answer)"
        return "\"\(text)\""
    }

    static func pressCommandK() {
        guard let window,
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "k",
                charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40)
        else { return }
        NSApp.sendEvent(event)
    }

    static func run() {
        print("mode: \(ProcessInfo.processInfo.environment["MODE"] ?? "shown"); app active: \(NSApp.isActive)")
        print("lifecycle: \(Seen.log)")
        print("window title: \"\(window?.title ?? "no window")\"")
        print("toolbar items: \(toolbarItems())")
        print("preference at the root: \(Seen.preference)")
        print("tooltip at the visible Text: \(tooltip(at: "visible"))")
        print("tooltip at the subject: \(tooltip(at: "subject"))")
        Seen.log = []
        pressCommandK()
        after(0.5) {
            print("Command-K: \(Seen.log)")
            NSApp.terminate(nil)
        }
    }
}
