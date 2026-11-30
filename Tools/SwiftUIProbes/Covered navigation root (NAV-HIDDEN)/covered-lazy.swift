// Covered navigation root, lazy containers (NAV-COVERED, 2026-11-30). The
// companion of covered.swift, for the owner's ruling A-NAVHIDDEN-1 (b): while a
// screen is pushed over a NavigationStack's root, does SwiftUI evaluate the
// changed rows of a covered LAZY container other than a List?
//
// E. The root lists five rows in a ScrollView { LazyVStack }, each row's label
//    reading `count`. A screen is pushed; `count` is written; the screen is
//    popped. Which bodies run in each step?
// F. The same with the rows as a Table's cells (one column).
// G. The same with the rows in a ScrollView { LazyVGrid }.
// H. Controls: E, F and G with nothing pushed (the root on screen), a write
//    of `count`.
//
// A @main program, built alone with -parse-as-library; macOS 15, a window
// placed off-screen.
import AppKit
import SwiftUI

@MainActor enum Seen {
    static var ran: [String] = []
    static func report(_ step: String) {
        print(" \(step): bodies=\(ran)")
        ran = []
    }
}

@MainActor final class Model: ObservableObject {
    @Published var count = 0
    @Published var path: [Int] = []
}

struct Row: View {
    let n: Int
    let count: Int
    var body: some View {
        MainActor.assumeIsolated { Seen.ran.append("row \(n)") }
        return Text("row \(n) count=\(count)")
    }
}

struct Item: Identifiable {
    let id: Int
}

enum Kind { case lazyStack, table, lazyGrid }

struct Root: View {
    @ObservedObject var m: Model
    let kind: Kind
    var body: some View {
        MainActor.assumeIsolated { Seen.ran.append("root count=\(m.count)") }
        let count = m.count
        return Group {
            switch kind {
            case .lazyStack:
                ScrollView {
                    LazyVStack {
                        ForEach(0..<5, id: \.self) { n in
                            NavigationLink(value: n) { Row(n: n, count: count) }
                        }
                    }
                }
            case .table:
                Table((0..<5).map(Item.init)) {
                    TableColumn("n") { item in Row(n: item.id, count: count) }
                }
            case .lazyGrid:
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible())]) {
                        ForEach(0..<5, id: \.self) { n in
                            NavigationLink(value: n) { Row(n: n, count: count) }
                        }
                    }
                }
            }
        }
        .navigationDestination(for: Int.self) { id in Text("screen \(id)") }
    }
}

struct Host: View {
    @ObservedObject var m: Model
    let kind: Kind
    var body: some View {
        NavigationStack(path: $m.path) { Root(m: m, kind: kind) }
            .frame(width: 500, height: 300)
    }
}

@MainActor var keep: [NSWindow] = []
@MainActor func spin(_ s: TimeInterval = 0.6) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

typealias Step = (String, @MainActor (Model) -> Void)

@MainActor func run(_ title: String, kind: Kind, _ steps: [Step]) {
    let m = Model()
    Seen.ran = []
    print("=== \(title)")
    let h = NSHostingView(rootView: Host(m: m, kind: kind))
    h.frame = NSRect(x: 0, y: 0, width: 500, height: 300)
    let w = NSWindow(
        contentRect: NSRect(x: -3000, y: -3000, width: 500, height: 300), styleMask: [.titled],
        backing: .buffered, defer: false)
    w.contentView = h
    w.makeKeyAndOrderFront(nil)
    keep.append(w)
    NSApp.activate(ignoringOtherApps: true)
    spin(0.8)
    Seen.report("start")
    for (name, step) in steps {
        step(m)
        spin()
        Seen.report(name)
    }
    w.orderOut(nil)
    spin(0.3)
}

@MainActor func set(_ name: String, _ f: @escaping @MainActor (Model) -> Void) -> Step { (name, f) }

@MainActor let covered: [Step] = [
    set("path = [2]") { $0.path = [2] },
    set("count = 1 (the model the root observes)") { $0.count = 1 },
    set("count = 2") { $0.count = 2 },
    set("path = [] (popped)") { $0.path = [] },
]

@MainActor let uncovered: [Step] = [
    set("count = 1") { $0.count = 1 },
]

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setvbuf(stdout, nil, _IOLBF, 0)
            NSApplication.shared.setActivationPolicy(.accessory)
            run("E a ScrollView { LazyVStack } under a pushed screen", kind: .lazyStack, covered)
            run("F a Table under a pushed screen", kind: .table, covered)
            run("G a ScrollView { LazyVGrid } under a pushed screen", kind: .lazyGrid, covered)
            run("H control: LazyVStack, nothing pushed", kind: .lazyStack, uncovered)
            run("H control: Table, nothing pushed", kind: .table, uncovered)
            run("H control: LazyVGrid, nothing pushed", kind: .lazyGrid, uncovered)
        }
    }
}
