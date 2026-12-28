// What @Environment(\.lineLimit) reads under each form of lineLimit(_:), and
// whether a limit written closer in keeps the lines an outer
// lineLimit(_:reservesSpace:) reserves.
//
// Each reader is hosted in an NSHostingView in a borderless window off screen.
// "reads" is the value its body saw; "height" a one-line Text's, by a
// GeometryReader behind it.
//
//   swiftc -parse-as-library -target arm64-apple-macos15.0 linelimit.swift -o "$TMPDIR/linelimit"
//   "$TMPDIR/linelimit" | diff linelimit.out -
import AppKit
import SwiftUI

@MainActor var seen: [String: String] = [:]

struct Reader: View {
    @Environment(\.lineLimit) var limit
    let name: String

    var body: some View {
        let _ = MainActor.assumeIsolated { seen[name] = "reads \(limit.map(String.init) ?? "nil")" }
        Text("x")
    }
}

struct Height: View {
    let name: String

    var body: some View {
        Text("x").background(
            GeometryReader { geometry in
                let _ = MainActor.assumeIsolated { seen[name] = "height \(geometry.size.height)" }
                Color.clear
            })
    }
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            NSApplication.shared.setActivationPolicy(.accessory)
            let view = VStack {
                Group {
                    Reader(name: "a1 no limit")
                    Reader(name: "a2 lineLimit(3)").lineLimit(3)
                    Reader(name: "a3 lineLimit(0)").lineLimit(0)
                    Reader(name: "a4 lineLimit(-2)").lineLimit(-2)
                    Reader(name: "a5 lineLimit(nil) in lineLimit(3)").lineLimit(nil).lineLimit(3)
                    Reader(name: "a6 lineLimit(3, reservesSpace: true)").lineLimit(3, reservesSpace: true)
                    Reader(name: "a7 lineLimit(2...5)").lineLimit(2...5)
                    Reader(name: "a8 lineLimit(2...)").lineLimit(2...)
                    Reader(name: "a9 lineLimit(...4)").lineLimit(...4)
                }
                Group {
                    Height(name: "b1 no limit")
                    Height(name: "b2 lineLimit(3, reservesSpace: true)").lineLimit(3, reservesSpace: true)
                    Height(name: "b3 lineLimit(5) in b2's").lineLimit(5).lineLimit(3, reservesSpace: true)
                    Height(name: "b4 environment(5) in b2's").environment(\.lineLimit, 5).lineLimit(3, reservesSpace: true)
                    Height(name: "b5 environment(nil) in b2's").environment(\.lineLimit, nil).lineLimit(3, reservesSpace: true)
                }
            }
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 300, height: 900)
            let window = NSWindow(
                contentRect: NSRect(x: -5000, y: -5000, width: 300, height: 900), styleMask: [.borderless],
                backing: .buffered, defer: false)
            window.contentView = host
            window.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            for (name, value) in seen.sorted(by: { $0.key < $1.key }) { print("\(name): \(value)") }
        }
    }
}
