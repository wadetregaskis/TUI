// Covered middle screen, its appearance (NAV-HIDDEN, 2026-12-24). When a pushed
// screen is covered by one pushed from it, does SwiftUI's NavigationStack say it
// disappeared, and is its `.task` cancelled? And the root's? What is said when
// the screen over it is popped?
//
// The root pushes a middle screen, the middle a top one. Each logs onAppear,
// onDisappear, and its `.task`'s start and cancellation.
//
// A @main program, built alone with -parse-as-library; macOS 15, a window
// placed off-screen, never activated. It ends by itself.
import AppKit
import SwiftUI

@MainActor enum Seen {
    static var said: [String] = []
    static func report(_ step: String) {
        print(" \(step): \(said)")
        said = []
    }
}

@MainActor final class Model: ObservableObject {
    @Published var path = NavigationPath()
}

struct Logged: ViewModifier {
    let name: String
    func body(content: Content) -> some View {
        content
            .onAppear { Seen.said.append("\(name) appeared") }
            .onDisappear { Seen.said.append("\(name) disappeared") }
            .task {
                Seen.said.append("\(name) task started")
                try? await Task.sleep(for: .seconds(600))
                Seen.said.append("\(name) task cancelled")
            }
    }
}

struct Host: View {
    @ObservedObject var m: Model
    var body: some View {
        NavigationStack(path: $m.path) {
            Text("root")
                .modifier(Logged(name: "root"))
                .navigationDestination(for: Int.self) { _ in
                    Text("middle")
                        .modifier(Logged(name: "middle"))
                        .navigationDestination(for: String.self) { _ in
                            Text("top").modifier(Logged(name: "top"))
                        }
                }
        }
        .frame(width: 500, height: 300)
    }
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setvbuf(stdout, nil, _IOLBF, 0)
            NSApplication.shared.setActivationPolicy(.accessory)
            func spin(_ s: TimeInterval = 1) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
            let m = Model()
            let window = NSWindow(
                contentRect: NSRect(x: -3000, y: -3000, width: 500, height: 300), styleMask: [.titled],
                backing: .buffered, defer: false)
            window.contentView = NSHostingView(rootView: Host(m: m))
            window.orderFrontRegardless()
            spin()
            Seen.report("start")
            m.path.append(1)
            spin()
            Seen.report("the middle pushed")
            m.path.append("x")
            spin()
            Seen.report("the top pushed over the middle")
            spin()
            Seen.report("still")
            m.path.removeLast()
            spin()
            Seen.report("the top popped")
            m.path.removeLast()
            spin()
            Seen.report("the middle popped")
            window.orderOut(nil)
        }
    }
}
