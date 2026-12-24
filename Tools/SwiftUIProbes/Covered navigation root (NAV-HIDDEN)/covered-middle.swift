// Covered middle screen (NAV-HIDDEN, 2026-12-22). What SwiftUI's
// NavigationStack does with a pushed screen that is itself COVERED by a
// screen pushed from it, when something the covered screen reads changes:
//
// The root pushes a middle screen (an Int). The middle screen reads an
// observed model (`count`) and its own @State (`local`), and declares
// navigationDestination(for: String.self), building the top screen from
// values its body captured. The top screen (a String) is pushed over it.
// Then `count` is written from outside, the middle's @State is written
// (through a closure the middle left), and the top's own @State is written.
// Which bodies run in each step, and does the top screen show the NEW
// captured values, i.e. is its destination taken from a re-run of the
// covered middle screen's body, as it is from a covered root's?
//
// E. The middle declares the destination and is covered.
// F. The same, but the destination for String is declared by the ROOT, and
//    the middle only reads the model: does a covered middle's body run at all
//    when it declares nothing?
//
// A @main program, built alone with -parse-as-library; macOS 15, a window
// placed off-screen. It ends by itself.
import AppKit
import SwiftUI

@MainActor enum Seen {
    static var ran: [String] = []
    static var top = ""
    static var setLocal: ((Int) -> Void)?
    static var tapTop: (() -> Void)?
    static func report(_ step: String) {
        print(" \(step): bodies=\(ran) top=\"\(top)\"")
        ran = []
    }
}

@MainActor final class Model: ObservableObject {
    @Published var count = 0
    @Published var path = NavigationPath()
}

struct Top: View {
    let name: String
    let count: Int
    let local: Int
    @State private var taps = 0
    var body: some View {
        let text = "top \(name) captured count=\(count) local=\(local) taps=\(taps)"
        MainActor.assumeIsolated {
            Seen.ran.append("top")
            Seen.top = text
            Seen.tapTop = { taps += 1 }
        }
        return Text(text)
    }
}

struct Middle: View {
    @ObservedObject var m: Model
    let id: Int
    let declares: Bool
    @State private var local = 0
    var body: some View {
        MainActor.assumeIsolated {
            Seen.ran.append("middle count=\(m.count) local=\(local)")
            Seen.setLocal = { local = $0 }
        }
        let count = m.count
        let captured = local
        let content = VStack {
            Text("middle \(id) count=\(count)")
            NavigationLink("on", value: "x")
        }
        return Group {
            if declares {
                content.navigationDestination(for: String.self) { name in
                    Top(name: name, count: count, local: captured)
                }
            } else {
                content
            }
        }
    }
}

struct Root: View {
    @ObservedObject var m: Model
    let middleDeclares: Bool
    var body: some View {
        MainActor.assumeIsolated { Seen.ran.append("root count=\(m.count)") }
        let count = m.count
        let base = VStack { NavigationLink("in", value: 1) }
            .navigationDestination(for: Int.self) { id in
                Middle(m: m, id: id, declares: middleDeclares)
            }
        return Group {
            if middleDeclares {
                base
            } else {
                base.navigationDestination(for: String.self) { name in
                    Top(name: name, count: count, local: -1)
                }
            }
        }
    }
}

struct Host: View {
    @ObservedObject var m: Model
    let middleDeclares: Bool
    var body: some View {
        NavigationStack(path: $m.path) { Root(m: m, middleDeclares: middleDeclares) }
            .frame(width: 500, height: 300)
    }
}

@MainActor var keep: [NSWindow] = []
@MainActor func spin(_ s: TimeInterval = 0.6) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

typealias Step = (String, @MainActor (Model) -> Void)

@MainActor func run(_ title: String, middleDeclares: Bool, _ steps: [Step]) {
    let m = Model()
    Seen.ran = []; Seen.top = ""; Seen.setLocal = nil; Seen.tapTop = nil
    print("=== \(title)")
    let h = NSHostingView(rootView: Host(m: m, middleDeclares: middleDeclares))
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
            let steps: [Step] = [
                set("path = [1] (the middle pushed)") { $0.path.append(1) },
                set("count = 1 (middle on top)") { $0.count = 1 },
                set("path = [1, x] (the top pushed over the middle)") { $0.path.append("x") },
                set("count = 2 (the model the covered middle observes)") { $0.count = 2 },
                set("count = 2 again (the same value)") { $0.count = 2 },
                set("middle @State local = 5") { _ in Seen.setLocal?(5) },
                set("the top screen's own @State written") { _ in Seen.tapTop?() },
                set("count = 3") { $0.count = 3 },
                set("path = [1] (the top popped)") { $0.path.removeLast() },
            ]
            run("E the middle declares the top's destination, and is covered by it", middleDeclares: true, steps)
            run("F the root declares the top's destination; the covered middle declares nothing",
                middleDeclares: false, steps)
        }
    }
}
