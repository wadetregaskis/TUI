// How large SwiftUI makes a sheet on macOS when the app says nothing about its
// size, and under each PresentationSizing, for content of several kinds.
//
// Each case presents a sheet over a 700 x 500 window placed off screen and
// prints the sheet window's content size (NSWindow.attachedSheet) and the
// frame the sheet's content was given (a GeometryReader behind it).
//
//   swiftc -parse-as-library -target arm64-apple-macos15.0 sheetsize.swift -o "$TMPDIR/sheetsize"
//   "$TMPDIR/sheetsize" | diff sheetsize.out -
import AppKit
import SwiftUI

@MainActor var keep: [NSWindow] = []
@MainActor var contentSize: CGSize?

@MainActor func spin(_ s: Double = 0.5) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

func s(_ size: CGSize) -> String { String(format: "%g x %g", size.width, size.height) }

/// Records the size the sheet's content was given.
struct Sized<Content: View>: View {
    let content: Content

    var body: some View {
        content.background(
            GeometryReader { geometry in
                let size = geometry.size
                let _ = MainActor.assumeIsolated { contentSize = size }
                Color.clear
            })
    }
}

final class Model: ObservableObject {
    @Published var shows = false
}

struct Page<SheetContent: View>: View {
    @ObservedObject var model: Model
    let sheet: SheetContent

    var body: some View {
        Color.white
            .sheet(isPresented: $model.shows) { sheet }
    }
}

@MainActor func run<V: View>(_ title: String, _ sheet: V) {
    contentSize = nil
    let model = Model()
    let h = NSHostingView(rootView: AnyView(Page(model: model, sheet: sheet)))
    let size = CGSize(width: 700, height: 500)
    h.frame = NSRect(origin: .zero, size: size)
    let w = NSWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.titled],
        backing: .buffered, defer: false)
    w.contentView = h
    w.orderFrontRegardless()
    keep.append(w)
    spin(0.3)
    model.shows = true
    spin(1.2)
    let attached = w.attachedSheet
    let sheetSize = attached.map { $0.contentRect(forFrameRect: $0.frame).size }
    print("== \(title)")
    print("  sheet window: \(sheetSize.map(s) ?? "no sheet attached")")
    print("  content given: \(contentSize.map(s) ?? "its body never ran")")
    model.shows = false
    spin(0.8)
    w.orderOut(nil)
    spin(0.2)
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApp.finishLaunching()
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
            let small = Color.red.frame(width: 120, height: 60)
            let wide = Color.red.frame(width: 640, height: 60)
            let label = Text("A short line of text")
            let long = Text(String(repeating: "A long line of text that goes on. ", count: 12))
            let flexible = Color.red
            let form = Form {
                TextField("Name", text: .constant("Maria"))
                Toggle("Enabled", isOn: .constant(true))
            }
            let padded = VStack {
                Text("Title").font(.headline)
                Text("Some words under the title.")
                Button("Done") {}
            }
            .padding()

            // --- no sizing stated: .automatic ---
            run("no sizing: a fixed 120 x 60", Sized(content: small))
            run("no sizing: a fixed 640 x 60", Sized(content: wide))
            run("no sizing: a short Text", Sized(content: label))
            run("no sizing: a long Text", Sized(content: long))
            run("no sizing: a flexible Color", Sized(content: flexible))
            run("no sizing: a Form of a field and a toggle", Sized(content: form))
            run("no sizing: a padded VStack of two Texts and a Button", Sized(content: padded))

            // --- each named sizing, for the fixed 120 x 60, the short Text and the flexible Color ---
            run(".automatic: a fixed 120 x 60", Sized(content: small).presentationSizing(.automatic))
            run(".fitted: a fixed 120 x 60", Sized(content: small).presentationSizing(.fitted))
            run(".form: a fixed 120 x 60", Sized(content: small).presentationSizing(.form))
            run(".page: a fixed 120 x 60", Sized(content: small).presentationSizing(.page))
            run(".fitted: a short Text", Sized(content: label).presentationSizing(.fitted))
            run(".form: a short Text", Sized(content: label).presentationSizing(.form))
            run(".page: a short Text", Sized(content: label).presentationSizing(.page))
            run(".fitted: a flexible Color", Sized(content: flexible).presentationSizing(.fitted))
            run(".form: a flexible Color", Sized(content: flexible).presentationSizing(.form))
            run(".page: a flexible Color", Sized(content: flexible).presentationSizing(.page))
            run(".form: a long Text", Sized(content: long).presentationSizing(.form))
            run(".form: a Form of a field and a toggle", Sized(content: form).presentationSizing(.form))
        }
    }
}
