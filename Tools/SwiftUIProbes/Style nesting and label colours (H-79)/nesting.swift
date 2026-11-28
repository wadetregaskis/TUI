import AppKit
import SwiftUI

// Two questions from bug hunt H-79 (FSTY-3, FSTY-6).
//
//   nest    under a custom style of each kind, a control of the same kind placed
//           in the configuration's own content (or label, title, icon): does it
//           draw in the custom style or the default? Each style's body is tagged:
//           it records `path + tag` on appear and passes `path + tag` down the
//           environment, so a nested control drawn in the style records the tag
//           twice ("A", "AA"); one in the default style records it once.
//           "Pass" styles build `X(configuration)` in their own body, which shows
//           what that initialiser resolves to (the next style out, or the
//           default) beside what the content resolves to.
//   colour  the ink of a button's label, by style and by how the label is
//           spelled: `Button("Title")` against `Button {} label: { Text("Title") }`.
//           The ink is the drawn pixel farthest from the white background, as
//           sRGB; `n` counts the pixels not near white.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 nesting.swift -o "$TMPDIR/nesting"
//   "$TMPDIR/nesting" | diff nesting.out -

@MainActor var keep: [NSWindow] = []
@MainActor var log: [String] = []

/// A borderless window that can be key, so controls draw in an active window's colours.
final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor func host<V: View>(_ view: V, size: CGSize) -> NSView {
    let hosting = NSHostingView(rootView: view)
    hosting.frame = NSRect(origin: .zero, size: size)
    let window = KeyableWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless],
        backing: .buffered, defer: false)
    window.contentView = hosting
    window.makeKeyAndOrderFront(nil)
    keep.append(window)
    NSApplication.shared.activate(ignoringOtherApps: true)
    window.makeKey()
    hosting.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    return hosting
}

struct PathKey: EnvironmentKey { static let defaultValue = "" }
extension EnvironmentValues {
    var probePath: String {
        get { self[PathKey.self] }
        set { self[PathKey.self] = newValue }
    }
}

/// Records `path + tag` once it appears and hands `path + tag` to its content.
struct Tagged<Content: View>: View {
    let tag: String
    let content: Content
    @Environment(\.probePath) private var path
    var body: some View {
        content
            .environment(\.probePath, path + tag)
            .onAppear { log.append(path + tag) }
    }
}

extension View {
    func tagged(_ tag: String) -> some View { Tagged(tag: tag, content: self) }
}

// MARK: Styles

struct TagGroupBox: GroupBoxStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View {
        VStack { configuration.label; configuration.content }.tagged(tag)
    }
}
struct PassGroupBox: GroupBoxStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View { GroupBox(configuration).tagged(tag) }
}
/// A style whose body draws a fresh group box of its own, not the configuration's.
struct FreshGroupBox: GroupBoxStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View {
        VStack { configuration.content; GroupBox("Fresh") { Text("f") } }.tagged(tag)
    }
}
struct TagLabel: LabelStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View {
        HStack { configuration.icon; configuration.title }.tagged(tag)
    }
}
struct PassLabel: LabelStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View { Label(configuration).tagged(tag) }
}
struct TagLabeledContent: LabeledContentStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View {
        HStack { configuration.label; configuration.content }.tagged(tag)
    }
}
struct PassLabeledContent: LabeledContentStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View { LabeledContent(configuration).tagged(tag) }
}
struct TagToggle: ToggleStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View { configuration.label.tagged(tag) }
}
struct TagButton: ButtonStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View { configuration.label.tagged(tag) }
}
struct PassPrimitiveButton: PrimitiveButtonStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View { Button(configuration).tagged(tag) }
}
struct TagProgress: ProgressViewStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View {
        VStack { configuration.label; Text("bar") }.tagged(tag)
    }
}
struct TagControlGroup: ControlGroupStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View { HStack { configuration.content }.tagged(tag) }
}
struct TagForm: FormStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View { VStack { configuration.content }.tagged(tag) }
}
struct TagDisclosure: DisclosureGroupStyle {
    let tag: String
    func makeBody(configuration: Configuration) -> some View {
        VStack { configuration.label; configuration.content }.tagged(tag)
    }
}

@MainActor func nest<V: View>(_ name: String, @ViewBuilder _ view: () -> V) {
    log = []
    _ = host(view(), size: CGSize(width: 300, height: 200))
    print("nest \(name): \(Array(Set(log)).sorted { ($0.count, $0) < ($1.count, $1) }.joined(separator: " "))")
}

// MARK: Colour

@MainActor func ink<V: View>(_ name: String, @ViewBuilder _ view: () -> V) {
    let h = host(view().padding(8).frame(width: 200, height: 40, alignment: .topLeading).background(Color.white),
        size: CGSize(width: 200, height: 40))
    guard let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { print("colour \(name): no rep"); return }
    h.cacheDisplay(in: h.bounds, to: rep)
    var best = (r: 1.0, g: 1.0, b: 1.0), bestDistance = 0.0, count = 0
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            let (r, g, b) = (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
            let distance = (1 - r) + (1 - g) + (1 - b)
            if distance > 0.3 { count += 1 }
            if distance > bestDistance { bestDistance = distance; best = (r, g, b) }
        }
    }
    print(String(format: "colour %@: ink=(%.2f, %.2f, %.2f) n=%d", name, best.r, best.g, best.b, count))
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.finishLaunching()
            NSApplication.shared.activate(ignoringOtherApps: true)

            nest("GroupBox in content") { GroupBox("Outer") { GroupBox("Inner") { Text("x") } }.groupBoxStyle(TagGroupBox(tag: "A")) }
            nest("GroupBox in content, inner styled B") {
                GroupBox("Outer") { GroupBox("Inner") { Text("x") }.groupBoxStyle(TagGroupBox(tag: "B")) }
                    .groupBoxStyle(TagGroupBox(tag: "A"))
            }
            nest("GroupBox in content, restated A") {
                GroupBox("Outer") { GroupBox("Inner") { Text("x") }.groupBoxStyle(TagGroupBox(tag: "A")) }
                    .groupBoxStyle(TagGroupBox(tag: "A"))
            }
            nest("GroupBox beside, not in") {
                VStack { GroupBox("One") { Text("x") }; GroupBox("Two") { Text("y") } }.groupBoxStyle(TagGroupBox(tag: "A"))
            }
            nest("GroupBox in label") {
                GroupBox { Text("x") } label: { GroupBox("Inner") { Text("y") } }.groupBoxStyle(TagGroupBox(tag: "A"))
            }
            nest("GroupBox(configuration) alone") {
                GroupBox("Outer") { GroupBox("Inner") { Text("x") } }.groupBoxStyle(PassGroupBox(tag: "P"))
            }
            nest("GroupBox pass over tag") {
                GroupBox("Outer") { GroupBox("Inner") { Text("x") } }
                    .groupBoxStyle(PassGroupBox(tag: "P")).groupBoxStyle(TagGroupBox(tag: "A"))
            }
            nest("GroupBox in content, tag over tag") {
                GroupBox("Outer") { GroupBox("Inner") { Text("x") } }
                    .groupBoxStyle(TagGroupBox(tag: "Q")).groupBoxStyle(TagGroupBox(tag: "A"))
            }
            nest("Label in title, tag over tag") {
                Label { Label("Inner", systemImage: "star") } icon: { Image(systemName: "circle") }
                    .labelStyle(TagLabel(tag: "Q")).labelStyle(TagLabel(tag: "L"))
            }
            nest("GroupBox fresh in the body") {
                GroupBox("Outer") { Text("x") }.groupBoxStyle(FreshGroupBox(tag: "Q"))
            }
            nest("GroupBox fresh in the body, over tag") {
                GroupBox("Outer") { Text("x") }.groupBoxStyle(FreshGroupBox(tag: "Q")).groupBoxStyle(TagGroupBox(tag: "A"))
            }
            nest("Label in title") {
                Label { Label("Inner", systemImage: "star") } icon: { Image(systemName: "circle") }.labelStyle(TagLabel(tag: "L"))
            }
            nest("Label in title, inner styled M") {
                Label { Label("Inner", systemImage: "star").labelStyle(TagLabel(tag: "M")) } icon: { Image(systemName: "circle") }
                    .labelStyle(TagLabel(tag: "L"))
            }
            nest("Label in icon") {
                Label { Text("Outer") } icon: { Label("Inner", systemImage: "star") }.labelStyle(TagLabel(tag: "L"))
            }
            nest("Label(configuration) alone") {
                Label { Label("Inner", systemImage: "star") } icon: { Image(systemName: "circle") }.labelStyle(PassLabel(tag: "P"))
            }
            nest("LabeledContent in content") {
                LabeledContent { LabeledContent("k", value: "v") } label: { Text("Outer") }
                    .labeledContentStyle(TagLabeledContent(tag: "C"))
            }
            nest("LabeledContent(configuration) alone") {
                LabeledContent { LabeledContent("k", value: "v") } label: { Text("Outer") }
                    .labeledContentStyle(PassLabeledContent(tag: "P"))
            }
            nest("Toggle in label") {
                Toggle(isOn: .constant(true)) { Toggle("Inner", isOn: .constant(false)) }.toggleStyle(TagToggle(tag: "T"))
            }
            nest("Button in label") { Button {} label: { Button("Inner") {} }.buttonStyle(TagButton(tag: "B")) }
            nest("Button(configuration) primitive") {
                Button {} label: { Button("Inner") {} }.buttonStyle(PassPrimitiveButton(tag: "P"))
            }
            nest("ProgressView in label") {
                ProgressView(value: 0.5) { ProgressView("Inner", value: 0.2) }.progressViewStyle(TagProgress(tag: "R"))
            }
            nest("ControlGroup in content") {
                ControlGroup { ControlGroup { Button("x") {} } }.controlGroupStyle(TagControlGroup(tag: "G"))
            }
            nest("Form in content") { Form { Form { Text("x") } }.formStyle(TagForm(tag: "F")) }
            nest("DisclosureGroup in content") {
                DisclosureGroup("Outer", isExpanded: .constant(true)) {
                    DisclosureGroup("Inner", isExpanded: .constant(true)) { Text("x") }
                }.disclosureGroupStyle(TagDisclosure(tag: "D"))
            }

            for (style, name) in [(0, "borderless"), (1, "plain"), (2, "automatic"), (3, "link")] {
                func styled<V: View>(_ v: V) -> AnyView {
                    switch style {
                    case 0: AnyView(v.buttonStyle(.borderless))
                    case 1: AnyView(v.buttonStyle(.plain))
                    case 2: AnyView(v.buttonStyle(.automatic))
                    default: AnyView(v.buttonStyle(.link))
                    }
                }
                ink("\(name) string") { styled(Button("Title") {}) }
                ink("\(name) Text label") { styled(Button {} label: { Text("Title") }) }
                ink("\(name) Label label") { styled(Button {} label: { Label("Title", systemImage: "star") }) }
            }
            ink("DisclosureGroup header") { DisclosureGroup("Title") { Text("Body") } }
            ink("Text alone") { Text("Title") }
            ink("Text secondary") { Text("Title").foregroundStyle(.secondary) }
            ink("Text tertiary") { Text("Title").foregroundStyle(.tertiary) }
            ink("borderless string, tint red") { Button("Title") {}.buttonStyle(.borderless).tint(.red) }
            ink("borderless Text label, tint red") { Button {} label: { Text("Title") }.buttonStyle(.borderless).tint(.red) }
            ink("Text in the tint") { Text("Title").foregroundStyle(.tint) }
            ink("borderless string, tint accentColor") { Button("Title") {}.buttonStyle(.borderless).tint(.accentColor) }
            print("key window: \(NSApplication.shared.keyWindow != nil), active: \(NSApplication.shared.isActive)")
        }
    }
}
