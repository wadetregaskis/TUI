// Whether a modifier written on a `Group` of two views reaches each member, so
// the container round the group still has two children, or makes the group one
// view; and, for the modifiers that do something besides draw, whether that
// happens once for the group or once for each member.
//
// Readings:
// - layout: `HStack(spacing: 30) { Group { a; b }.modifier }`, each member a
//   10-point square reporting its frame. "members" = side by side 30 points
//   apart, two children; anything else prints the frames.
// - list: how many `NSTableView` rows a `List { Group { a; b }.modifier }`
//   makes: two = a row for each member.
// - counts: a preference's reduced value, `onPreferenceChange` and
//   `onGeometryChange` calls, sheets, alerts and popovers presented, toolbar
//   items made.
//
// Build: xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 groups.swift -o "$TMPDIR/groups"
import AppKit
import SwiftUI

@MainActor var keep: [NSWindow] = []
@MainActor func host<V: View>(_ v: V, size: CGSize, titled: Bool = false) -> (NSWindow, NSHostingView<AnyView>) {
    let h = NSHostingView(rootView: AnyView(v))
    h.frame = NSRect(origin: .zero, size: size)
    let w = NSWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size),
        styleMask: titled ? [.titled, .closable] : [.borderless], backing: .buffered, defer: false)
    w.contentView = h
    w.orderFrontRegardless()
    keep.append(w)
    h.layoutSubtreeIfNeeded()
    return (w, h)
}
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor final class Frames {
    static var frames: [String: CGRect] = [:]
    static var counts: [String: Int] = [:]
    static var values: [String: [Int]] = [:]
}

/// A 10-point square that reports where it was put.
struct Square: View {
    let key: String
    var body: some View {
        Color.blue.frame(width: 10, height: 10)
            .background(
                GeometryReader { g in
                    Color.clear.onAppear { Frames.frames[key] = g.frame(in: .global) }
                })
    }
}

struct SumKey: PreferenceKey {
    static let defaultValue = 0
    static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}

struct ListKey: PreferenceKey {
    static let defaultValue: [Int] = []
    static func reduce(value: inout [Int], nextValue: () -> [Int]) { value += nextValue() }
}

struct AnchorsKey: PreferenceKey {
    static let defaultValue: [Anchor<CGRect>] = []
    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) { value += nextValue() }
}

typealias Modifier = (AnyView) -> AnyView

@MainActor func layout(_ name: String, _ modify: Modifier) {
    let a = "\(name).a"
    let b = "\(name).b"
    _ = host(
        HStack(spacing: 30) { modify(AnyView(Group { Square(key: a); Square(key: b) })) }.frame(width: 300, height: 200),
        size: CGSize(width: 300, height: 200))
    spin(0.15)
    guard let fa = Frames.frames[a], let fb = Frames.frames[b] else {
        print(pad("layout \(name)") + "a=\(Frames.frames[a].map(desc) ?? "-") b=\(Frames.frames[b].map(desc) ?? "-")")
        return
    }
    let members = fa.minY == fb.minY && fb.minX - fa.maxX == 30
    print(pad("layout \(name)") + (members ? "members" : "ONE VIEW a=\(desc(fa)) b=\(desc(fb))"))
}

func desc(_ r: CGRect) -> String { "(\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)))" }
func pad(_ s: String) -> String { s.padding(toLength: 46, withPad: " ", startingAt: 0) }

@MainActor func tables(in view: NSView) -> [NSTableView] {
    if let table = view as? NSTableView { return [table] }
    return view.subviews.flatMap { tables(in: $0) }
}

@MainActor func listRows(_ name: String, _ modify: Modifier) {
    let (_, h) = host(
        List { modify(AnyView(Group { Text("a"); Text("b") })) }, size: CGSize(width: 300, height: 300))
    spin(0.4)
    h.layoutSubtreeIfNeeded()
    let rows = tables(in: h).map { "\($0.numberOfRows)" }.joined(separator: ",")
    print(pad("list \(name)") + "rows=\(rows)")
}

let pairs: [(String, Modifier)] = [
    ("(none)", { $0 }),
    ("overlay", { AnyView($0.overlay { Color.clear }) }),
    ("background {}", { AnyView($0.background { Color.clear }) }),
    ("background(_:in:)", { AnyView($0.background(.red, in: Rectangle())) }),
    ("clipped", { AnyView($0.clipped()) }),
    ("clipShape", { AnyView($0.clipShape(Rectangle())) }),
    ("mask", { AnyView($0.mask { Color.black }) }),
    ("aspectRatio", { AnyView($0.aspectRatio(1, contentMode: .fit)) }),
    ("containerRelativeFrame", { AnyView($0.containerRelativeFrame(.vertical)) }),
    ("safeAreaPadding", { AnyView($0.safeAreaPadding(0)) }),
    ("safeAreaInset", { AnyView($0.safeAreaInset(edge: .top) { EmptyView() }) }),
    ("containerShape", { AnyView($0.containerShape(Rectangle())) }),
    ("visualEffect", { AnyView($0.visualEffect { c, _ in c.offset(x: 0) }) }),
    ("scrollTransition", { AnyView($0.scrollTransition { c, _ in c }) }),
    ("transition", { AnyView($0.transition(.opacity)) }),
    ("coordinateSpace", { AnyView($0.coordinateSpace(.named("x"))) }),
    ("contextMenu", { AnyView($0.contextMenu { Button("x") {} }) }),
    ("onHover", { AnyView($0.onHover { _ in }) }),
    ("onContinuousHover", { AnyView($0.onContinuousHover { _ in }) }),
    ("pointerStyle", { AnyView($0.pointerStyle(.link)) }),
    ("focusable", { AnyView($0.focusable()) }),
    ("focused", { AnyView(FocusedHost(content: $0)) }),
    ("focusSection", { AnyView($0.focusSection()) }),
    ("focusedValue", { AnyView($0.focusedValue(\.probeValue, 1)) }),
    ("onKeyPress", { AnyView($0.onKeyPress { _ in .ignored }) }),
    ("onLongPressGesture", { AnyView($0.onLongPressGesture {}) }),
    ("draggable", { AnyView($0.draggable("x")) }),
    ("dropDestination", { AnyView($0.dropDestination(for: String.self) { _, _ in false }) }),
    ("onModifierKeysChanged", { AnyView($0.onModifierKeysChanged { _, _ in }) }),
    ("typeSelectEquivalent", { AnyView($0.typeSelectEquivalent("x")) }),
    ("sensoryFeedback", { AnyView($0.sensoryFeedback(.alignment, trigger: 1)) }),
    ("onSubmit", { AnyView($0.onSubmit {}) }),
    ("submitScope", { AnyView($0.submitScope()) }),
    ("refreshable", { AnyView($0.refreshable {}) }),
    ("onGeometryChange", { AnyView($0.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in }) }),
    ("onScrollVisibilityChange", { AnyView($0.onScrollVisibilityChange { _ in }) }),
    ("preference", { AnyView($0.preference(key: SumKey.self, value: 1)) }),
    ("transformPreference", { AnyView($0.transformPreference(SumKey.self) { $0 += 1 }) }),
    ("anchorPreference", { AnyView($0.anchorPreference(key: AnchorsKey.self, value: .bounds) { [$0] }) }),
    ("onPreferenceChange", { AnyView($0.onPreferenceChange(SumKey.self) { _ in }) }),
    ("overlayPreferenceValue", { AnyView($0.overlayPreferenceValue(SumKey.self) { _ in Color.clear }) }),
    ("backgroundPreferenceValue", { AnyView($0.backgroundPreferenceValue(SumKey.self) { _ in Color.clear }) }),
    ("sheet", { AnyView($0.sheet(isPresented: .constant(false)) { Text("s") }) }),
    ("alert", { AnyView($0.alert("x", isPresented: .constant(false)) {}) }),
    ("confirmationDialog", { AnyView($0.confirmationDialog("x", isPresented: .constant(false)) {}) }),
    ("popover", { AnyView($0.popover(isPresented: .constant(false)) { Text("p") }) }),
    ("fileImporter", { AnyView($0.fileImporter(isPresented: .constant(false), allowedContentTypes: []) { _ in }) }),
    ("inspector", { AnyView($0.inspector(isPresented: .constant(false)) { Text("i") }) }),
    ("navigationDestination", { AnyView($0.navigationDestination(isPresented: .constant(false)) { Text("d") }) }),
    ("toolbar", { AnyView($0.toolbar { ToolbarItem { Text("t") } }) }),
    ("toolbarBackground", { AnyView($0.toolbarBackground(.hidden, for: .windowToolbar)) }),
    ("toolbar(removing:)", { AnyView($0.toolbar(removing: .sidebarToggle)) }),
    ("searchable", { AnyView($0.searchable(text: .constant(""))) }),
    ("searchScopes", { AnyView($0.searchScopes(.constant(0)) { Text("s").tag(0) }) }),
    ("presentationDetents", { AnyView($0.presentationDetents([.medium])) }),
    ("interactiveDismissDisabled", { AnyView($0.interactiveDismissDisabled()) }),
    ("presentationBackground", { AnyView($0.presentationBackground(.red)) }),
    ("navigationSplitViewColumnWidth", { AnyView($0.navigationSplitViewColumnWidth(100)) }),
    ("inspectorColumnWidth", { AnyView($0.inspectorColumnWidth(100)) }),
    ("dialogSuppressionToggle", { AnyView($0.dialogSuppressionToggle(isSuppressed: .constant(false))) }),
    ("windowDismissBehavior", { AnyView($0.windowDismissBehavior(.disabled)) }),
    ("tabViewSidebarHeader", { AnyView($0.tabViewSidebarHeader { Text("h") }) }),
    ("transaction(body:)", { AnyView($0.transaction { _ in } body: { $0 }) }),
    ("listRowBackground", { AnyView($0.listRowBackground(Color.red)) }),
    ("listRowInsets", { AnyView($0.listRowInsets(EdgeInsets())) }),
    ("listRowSeparator", { AnyView($0.listRowSeparator(.hidden)) }),
    ("listRowSeparatorTint", { AnyView($0.listRowSeparatorTint(.red)) }),
    ("selectionDisabled", { AnyView($0.selectionDisabled()) }),
    ("deleteDisabled", { AnyView($0.deleteDisabled(true)) }),
    ("swipeActions", { AnyView($0.swipeActions { Button("x") {} }) }),
    ("contextMenu(forSelectionType:)", { AnyView($0.contextMenu(forSelectionType: Int.self) { _ in }) }),
]

/// `.focused` needs a `FocusState` of a view's own.
struct FocusedHost: View {
    let content: AnyView
    @FocusState private var focused: Bool
    var body: some View { content.focused($focused) }
}

struct ProbeValueKey: FocusedValueKey { typealias Value = Int }
extension FocusedValues {
    var probeValue: Int? {
        get { self[ProbeValueKey.self] }
        set { self[ProbeValueKey.self] = newValue }
    }
}

/// A member that sets `SumKey` to 1 itself, for `onPreferenceChange` on the group.
struct Setter: View {
    var body: some View { Color.blue.frame(width: 10, height: 10).preference(key: SumKey.self, value: 1) }
}

@MainActor func counts() {
    // A preference written on the group: the value the container reads.
    for (name, modify) in [
        ("preference value 1", { (v: AnyView) in AnyView(v.preference(key: SumKey.self, value: 1)) } as Modifier),
        ("transformPreference += 1", { AnyView($0.transformPreference(SumKey.self) { $0 += 1 }) }),
    ] {
        var seen: [Int] = []
        _ = host(
            VStack { modify(AnyView(Group { Square(key: "p1"); Square(key: "p2") })) }
                .onPreferenceChange(SumKey.self) { v in MainActor.assumeIsolated { seen.append(v) } },
            size: CGSize(width: 200, height: 200))
        spin(0.2)
        print(pad("count \(name)") + "summed value seen \(seen)")
    }
    var anchors = -1
    _ = host(
        VStack {
            Group { Square(key: "q1"); Square(key: "q2") }
                .anchorPreference(key: AnchorsKey.self, value: .bounds) { [$0] }
        }
        .backgroundPreferenceValue(AnchorsKey.self) { a in
            Color.clear.onAppear { anchors = a.count }
        }, size: CGSize(width: 200, height: 200))
    spin(0.2)
    print(pad("count anchorPreference") + "anchors \(anchors)")

    // onPreferenceChange on a group whose members each set the key to 1.
    var calls: [Int] = []
    _ = host(
        VStack {
            Group { Setter(); Setter() }.onPreferenceChange(SumKey.self) { v in MainActor.assumeIsolated { calls.append(v) } }
        }, size: CGSize(width: 200, height: 200))
    spin(0.2)
    print(pad("count onPreferenceChange") + "calls with \(calls)")

    // onGeometryChange on the group.
    var geometry: [CGFloat] = []
    _ = host(
        VStack {
            Group { Square(key: "g1"); Color.blue.frame(width: 20, height: 10) }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { geometry.append($0) }
        }, size: CGSize(width: 200, height: 200))
    spin(0.2)
    print(pad("count onGeometryChange") + "calls with \(geometry)")

    // Presentations shown with true, on the group and on one view (the
    // control): how many sheets the window has, how many times the sheet's
    // content appeared, and both again once AppKit ends the sheet it shows (a
    // second sheet queued behind the first is attached then).
    for kind in ["sheet", "alert"] {
        for group in [true, false] {
            var appeared = 0
            let shown = Text("s").frame(width: 50, height: 50).onAppear { appeared += 1 }
            let content: AnyView =
                group ? AnyView(Group { Square(key: "s1"); Square(key: "s2") }) : AnyView(Square(key: "s3"))
            let modified: AnyView =
                kind == "sheet"
                ? AnyView(content.sheet(isPresented: .constant(true)) { shown })
                : AnyView(content.alert("x", isPresented: .constant(true)) { Button("OK") {} })
            let (w, _) = host(VStack { modified }, size: CGSize(width: 300, height: 300), titled: true)
            spin(1.0)
            let first = (w.sheets.count, appeared)
            for s in w.sheets { w.endSheet(s) }
            spin(1.0)
            print(
                pad("count \(kind) presented, \(group ? "group" : "one view")")
                    + "sheets \(first.0) (content appeared \(first.1)); after ending: sheets \(w.sheets.count)"
                    + " (content appeared \(appeared))")
            for s in w.sheets { w.endSheet(s) }
            w.orderOut(nil)
            spin(0.3)
        }
    }
    // Whether a presentation modifier on a group is one modifier or one per
    // member: how often SwiftUI reads its `isPresented` binding, on the group
    // and on one view. A copy per member reads it per member.
    for kind in ["sheet", "alert", "popover"] {
        var reads: [String: Int] = [:]
        for group in [true, false] {
            var count = 0
            let binding = Binding(get: { count += 1; return false }, set: { _ in })
            let content: AnyView =
                group ? AnyView(Group { Square(key: "r1"); Square(key: "r2") }) : AnyView(Square(key: "r3"))
            let modified: AnyView =
                switch kind {
                case "sheet": AnyView(content.sheet(isPresented: binding) { Text("s") })
                case "alert": AnyView(content.alert("x", isPresented: binding) { Button("OK") {} })
                default: AnyView(content.popover(isPresented: binding) { Text("p") })
                }
            let (w, _) = host(VStack { modified }, size: CGSize(width: 300, height: 300), titled: true)
            spin(0.5)
            reads[group ? "group" : "one view"] = count
            w.orderOut(nil)
        }
        print(pad("count \(kind) binding reads") + "group \(reads["group"] ?? -1), one view \(reads["one view"] ?? -1)")
    }
    let before = Set(NSApp.windows.map(ObjectIdentifier.init))
    let (pw, _) = host(
        VStack {
            Group { Square(key: "o1"); Square(key: "o2") }.popover(isPresented: .constant(true)) { Text("p") }
        }, size: CGSize(width: 300, height: 300), titled: true)
    spin(1.0)
    let popovers = NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0 !== pw }
    print(pad("count popover presented") + "new windows \(popovers.count) \(popovers.map { String(describing: type(of: $0)) })")
    pw.orderOut(nil)

    // Toolbar items: on the group, and on one view (the control).
    for (name, content) in [
        ("count toolbar items, group", AnyView(Group { Square(key: "t1"); Square(key: "t2") }.toolbar { ToolbarItem { Text("T") } })),
        ("count toolbar items, one view", AnyView(Square(key: "t3").toolbar { ToolbarItem { Text("T") } })),
    ] {
        let (tw, _) = host(VStack { content }, size: CGSize(width: 400, height: 300), titled: true)
        spin(0.6)
        print(pad(name) + "\(tw.toolbar?.items.count ?? 0)")
        tw.orderOut(nil)
    }

    // safeAreaInset in a VStack: each member takes the width it is offered, so
    // side by side in an HStack they are spread apart; stacked here they show
    // whether they are still two children (spacing 30) or one.
    _ = host(
        VStack(spacing: 30) {
            Group { Square(key: "i1"); Square(key: "i2") }.safeAreaInset(edge: .top) { EmptyView() }
        }.frame(width: 300, height: 200), size: CGSize(width: 300, height: 200))
    spin(0.15)
    let i1 = Frames.frames["i1"] ?? .zero
    let i2 = Frames.frames["i2"] ?? .zero
    print(pad("layout safeAreaInset, VStack(spacing: 30)") + "a=\(desc(i1)) b=\(desc(i2)) gap \(Int(i2.minY - i1.maxY))")
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            print("macOS=\(ProcessInfo.processInfo.operatingSystemVersionString)")
            for (name, modify) in pairs { layout(name, modify) }
            for (name, modify) in pairs where name.hasPrefix("list") || name.hasPrefix("swipe") || name.hasPrefix("selection")
                || name.hasPrefix("delete") || name.hasPrefix("contextMenu") || name == "(none)" || name == "onHover"
                || name == "overlay"
            {
                listRows(name, modify)
            }
            counts()
        }
    }
}
