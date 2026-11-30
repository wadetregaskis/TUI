// Covered navigation root (NAV-HIDDEN, 2026-11-29). What SwiftUI's
// NavigationStack does with its ROOT while a screen is pushed over it, and
// with the destination the root declared, when something the root reads
// changes while it is covered:
//
// A. The root's body reads an observed model (`count`) and its own @State
//    (`local`), and lists five rows, each a NavigationLink(value:) whose label
//    logs its body. A screen is pushed. Then `count` is written from outside,
//    the root's @State is written (through a closure the root left), and the
//    pushed screen's own @State is written. Which bodies run in each step: the
//    root's, its rows', the pushed screen's?
// B. The root's navigationDestination(for:) builds the screen from values the
//    root's body captured (`count`, `local`). After each write above, does the
//    pushed screen show the NEW captured values, i.e. is the destination taken
//    from a re-run of the covered root's body?
// D. A and B again with the rows in an eager VStack, not a List.
// C. Controls: the same writes with nothing pushed (the root on screen), and a
//    write of `count` to the value it already has.
//
// The pushed screen's text is what SwiftUI drew it with: read back from the
// last body that ran (the probe logs every body). A @main program, built
// alone with -parse-as-library; macOS 15, a window placed off-screen.
import AppKit
import SwiftUI

@MainActor enum Seen {
    static var ran: [String] = []
    static var screen = ""
    static var setLocal: ((Int) -> Void)?
    static var tapScreen: (() -> Void)?
    static func report(_ step: String) {
        print(" \(step): bodies=\(ran) screen=\"\(screen)\"")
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

struct Pushed: View {
    let id: Int
    let count: Int
    let local: Int
    @State private var taps = 0
    var body: some View {
        let text = "screen \(id) captured count=\(count) local=\(local) taps=\(taps)"
        MainActor.assumeIsolated {
            Seen.ran.append("screen")
            Seen.screen = text
            Seen.tapScreen = { taps += 1 }
        }
        return Text(text)
    }
}

struct Root: View {
    @ObservedObject var m: Model
    let eager: Bool
    @State private var local = 0
    var body: some View {
        MainActor.assumeIsolated {
            Seen.ran.append("root count=\(m.count) local=\(local)")
            Seen.setLocal = { local = $0 }
        }
        let count = m.count
        let captured = local
        let rows = ForEach(0..<5, id: \.self) { n in
            NavigationLink(value: n) { Row(n: n, count: count) }
        }
        return Group {
            if eager { VStack { rows } } else { List { rows } }
        }
        .navigationDestination(for: Int.self) { id in
            Pushed(id: id, count: count, local: captured)
        }
    }
}

struct Host: View {
    @ObservedObject var m: Model
    let eager: Bool
    var body: some View {
        NavigationStack(path: $m.path) { Root(m: m, eager: eager) }
            .frame(width: 500, height: 300)
    }
}

@MainActor var keep: [NSWindow] = []
@MainActor func spin(_ s: TimeInterval = 0.6) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

typealias Step = (String, @MainActor (Model) -> Void)

@MainActor func run(_ title: String, eager: Bool = false, _ steps: [Step]) {
    let m = Model()
    Seen.ran = []; Seen.screen = ""
    print("=== \(title)")
    let h = NSHostingView(rootView: Host(m: m, eager: eager))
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

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setvbuf(stdout, nil, _IOLBF, 0)
            NSApplication.shared.setActivationPolicy(.accessory)
            run("A/B a screen pushed over the root; then what the root reads written", [
                set("path = [2]") { $0.path = [2] },
                set("count = 1 (the model the root observes)") { $0.count = 1 },
                set("count = 1 again (the same value)") { $0.count = 1 },
                set("root @State local = 5") { _ in Seen.setLocal?(5) },
                set("the pushed screen's own @State written") { _ in Seen.tapScreen?() },
                set("count = 2") { $0.count = 2 },
                set("path = [] (popped)") { $0.path = [] },
                set("path = [3] (pushed again)") { $0.path = [3] },
            ])
            run("D the same, the rows in an eager VStack rather than a List", eager: true, [
                set("path = [2]") { $0.path = [2] },
                set("count = 1 (the model the root observes)") { $0.count = 1 },
                set("root @State local = 5") { _ in Seen.setLocal?(5) },
                set("path = [] (popped)") { $0.path = [] },
            ])
            run("C control: nothing pushed, the root on screen", [
                set("count = 1") { $0.count = 1 },
                set("root @State local = 5") { _ in Seen.setLocal?(5) },
            ])
        }
    }
}
