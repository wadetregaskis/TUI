import AppKit
import SwiftUI

// DEFAULTFOCUS-FAR (2026-12-06): does `.defaultFocus($focus, 300)` focus row
// 300 of 400, far below the visible area, and scroll it into view? In a
// grouped `Form`, in a `GroupBox` of rows in a `ScrollView`, in an eager
// `VStack` in a `ScrollView` and in a `LazyVStack` in a `ScrollView`.
//
// Rows are text fields, "row 0" to "row 399", each `.focused($focus,
// equals: index)` (text fields, because they take the focus without Full
// Keyboard Access), in a 300 × 200 point key window; `small` is the control
// case, three rows with the default on the second. Each run is one case,
// named by its arguments: the container, then what asks for the focus:
//
// - plain: nothing; the window appears and settles;
// - first: the hosting view is made the window's first responder;
// - reset: `resetFocus(in:)` on a `focusScope` around the container;
// - write: the app writes 0 to the `@FocusState`, row 0 being on screen
//   (H-70 saw a write into a region carrying a default land on the default).
//
// The window's first responder, the binding as the body last read it, the
// scroll view's clip origin and the rows the container made are printed 1 s
// after. Run it as an app through `open`, which activates it: launched from a
// shell, the app is not active and its window never key (the
// `Focus state on rows off screen` and `Default focus priority` probes ran
// that way, which may be why neither saw a default at start). Built with
// `-D APP`, a `WindowGroup` opens the window instead, as an app's would, for
// the control case only: an argument there is taken as a file to open, and
// no window opens.
//
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 defaultfar.swift -o Probe.app/Contents/MacOS/Probe
//   (an Info.plist naming the executable, CFBundlePackageType APPL)
//   for c in small grouped groupbox eager lazy; do for m in plain first reset write; do
//     open -W -n --stdout "$PWD/defaultfar.out" Probe.app --args $c $m; done; done

@MainActor func find<T: NSView>(_ v: NSView, _ t: T.Type) -> T? {
    if let s = v as? T { return s }
    for c in v.subviews { if let s = find(c, t) { return s } }
    return nil
}

@MainActor func fields(_ v: NSView) -> [NSTextField] {
    var out: [NSTextField] = []
    if let f = v as? NSTextField, f.isEditable { out.append(f) }
    for c in v.subviews { out += fields(c) }
    return out
}

@MainActor func focusedRow(_ window: NSWindow) -> String {
    guard let responder = window.firstResponder else { return "nothing" }
    if let editor = responder as? NSTextView, editor.isFieldEditor,
       let field = editor.delegate as? NSTextField {
        return field.stringValue
    }
    if let field = responder as? NSTextField { return field.stringValue }
    return String(describing: type(of: responder))
}

@MainActor func origin(_ h: NSView) -> String {
    guard let sv = find(h, NSScrollView.self) else { return "none" }
    return "y=\(Int(sv.contentView.bounds.origin.y))"
}

enum Shape: String { case small, grouped, groupbox, eager, lazy }

@MainActor final class Seen {
    static var focus: Int?? = nil
    static var reset: (() -> Void)?
    static var write: ((Int?) -> Void)?
}

struct Row: View {
    let index: Int
    @State var text: String
    init(_ index: Int) { self.index = index; _text = State(initialValue: "row \(index)") }
    var body: some View { TextField("", text: $text) }
}

struct Rows: View {
    let shape: Shape
    let count: Int
    let target: Int
    @FocusState private var focus: Int?
    @Namespace private var scope
    @Environment(\.resetFocus) private var resetFocus

    var body: some View {
        Seen.focus = .some(focus)
        Seen.reset = { [resetFocus, scope] in resetFocus(in: scope) }
        Seen.write = { [_focus] value in _focus.wrappedValue = value }
        return content
            .defaultFocus($focus, target)
            .focusScope(scope)
            .frame(width: 300, height: 200)
    }

    @ViewBuilder var content: some View {
        switch shape {
        case .small: VStack { rows }
        case .grouped: Form { rows }.formStyle(.grouped)
        case .groupbox: ScrollView { GroupBox { rows } }
        case .eager: ScrollView { VStack { rows } }
        case .lazy: ScrollView { LazyVStack { rows } }
        }
    }

    var rows: some View {
        ForEach(0..<count, id: \.self) { Row($0).focused($focus, equals: $0) }
    }

}

@MainActor func report(shape: Shape, mode: String, window: NSWindow) {
    let view = window.contentView!
    print("\(shape.rawValue) \(mode) (\(fields(view).count) fields made):"
          + " focused \(focusedRow(window)), binding=\(String(describing: Seen.focus)), \(origin(view)) active=\(NSApp.isActive) key=\(window.isKeyWindow)")
}

final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
@MainActor func spin(_ s: Double = 0.4) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

#if APP
@main struct ProbeApp: App {
    let shape: Shape = CommandLine.arguments.count > 1 ? Shape(rawValue: CommandLine.arguments[1]) ?? .small : .small
    init() {
        setbuf(stdout, nil)
        Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { _ in
            MainActor.assumeIsolated {
                print("timed out: \(NSApp.windows.map { "\(type(of: $0)) visible=\($0.isVisible) key=\($0.isKeyWindow)" })")
                if let window = NSApp.windows.first(where: { $0.isVisible }) { report(shape: .small, mode: "app-late", window: window) }
                exit(2)
            }
        }
    }
    var body: some Scene {
        WindowGroup {
            Group {
                if shape == .small { Rows(shape: shape, count: 3, target: 1) } else { Rows(shape: shape, count: 400, target: 300) }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    report(shape: shape, mode: "app", window: NSApp.windows.first { $0.isVisible }!)
                    exit(0)
                }
            }
        }
    }
}
#else
@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            let arguments = CommandLine.arguments
            let shape = arguments.count > 1 ? Shape(rawValue: arguments[1]) ?? .small : .small
            let mode = arguments.count > 2 ? arguments[2] : "plain"
            let rows = shape == .small ? Rows(shape: shape, count: 3, target: 1) : Rows(shape: shape, count: 400, target: 300)
            let size = NSSize(width: 300, height: 200)
            let window = KeyWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 300), size: size),
                                   styleMask: [.titled], backing: .buffered, defer: false)
            if mode == "controller" {
                window.contentViewController = NSHostingController(rootView: rows)
            } else if mode == "late" {
                window.makeKeyAndOrderFront(nil)
                spin()
                let hosting = NSHostingView(rootView: rows)
                hosting.frame = NSRect(origin: .zero, size: size)
                window.contentView = hosting
            } else {
                let hosting = NSHostingView(rootView: rows)
                hosting.frame = NSRect(origin: .zero, size: size)
                window.contentView = hosting
            }
            window.makeKeyAndOrderFront(nil)
            spin(0.6)
            if mode == "first" { window.makeFirstResponder(window.contentView) }
            if mode == "reset" { Seen.reset?() }
            if mode == "write" { Seen.write?(0) }
            spin(1.0)
            report(shape: shape, mode: mode, window: window)
        }
    }
}
#endif
