// Whether a macOS SwiftUI Picker's option can be chosen under
// `.selectionDisabled()` and under `.disabled(true)`, in each style: reads back
// the enabled state of the AppKit control's items.
//   swiftc -parse-as-library -target arm64-apple-macos15 options.swift -o o && ./o
import AppKit
import SwiftUI

@MainActor var keep: [NSWindow] = []

@MainActor func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
    (view as? T).map { [$0] } ?? view.subviews.flatMap { views(type, in: $0) }
}

@MainActor func dump<V: View>(_ name: String, _ view: V) {
    let size = CGSize(width: 400, height: 200)
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless],
        backing: .buffered, defer: false)
    window.contentView = host
    window.orderFrontRegardless()
    keep.append(window)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    print("== \(name)")
    for popup in views(NSPopUpButton.self, in: host) {
        popup.menu?.update()
        for item in popup.itemArray { print("  menu item '\(item.title)' enabled=\(item.isEnabled) state=\(item.state.rawValue)") }
    }
    for control in views(NSSegmentedControl.self, in: host) {
        for index in 0..<control.segmentCount {
            print("  segment '\(control.label(forSegment: index) ?? "")' enabled=\(control.isEnabled(forSegment: index)) selected=\(control.isSelected(forSegment: index))")
        }
    }
    for matrix in views(NSMatrix.self, in: host) {
        for cell in matrix.cells { print("  radio cell '\(cell.title)' enabled=\(cell.isEnabled) state=\(cell.state.rawValue)") }
    }
    for button in views(NSButton.self, in: host) where !(button is NSPopUpButton) {
        print("  button '\(button.title)' enabled=\(button.isEnabled) state=\(button.state.rawValue)")
    }
}

struct Options: View {
    @State var choice: Int
    let modifier: String
    var body: some View {
        Picker("P", selection: $choice) {
            Text("Free").tag(1)
            switch modifier {
            case "tag.selectionDisabled": Text("Team").tag(2).selectionDisabled()
            case "selectionDisabled.tag": Text("Team").selectionDisabled().tag(2)
            case "selectionDisabled(false) outside": Text("Team").tag(2).selectionDisabled().selectionDisabled(false)
            case "selectionDisabled(false) inside": Text("Team").tag(2).selectionDisabled(false).selectionDisabled()
            case "disabled": Text("Team").tag(2).disabled(true)
            default: Text("Team").tag(2)
            }
            Text("Firm").tag(3)
        }
    }
}

@MainActor func each<S: PickerStyle>(_ style: S, _ name: String) {
    for modifier in ["tag.selectionDisabled", "selectionDisabled.tag", "selectionDisabled(false) outside", "selectionDisabled(false) inside", "disabled", "none"] {
        dump("\(name), \(modifier)", Options(choice: 1, modifier: modifier).pickerStyle(style))
    }
    dump("\(name), selected and disabled", Options(choice: 2, modifier: "tag.selectionDisabled").pickerStyle(style))
    dump(
        "\(name), a group",
        Picker("P", selection: .constant(1)) {
            Text("Free").tag(1)
            Group {
                Text("Team").tag(2)
                Text("Firm").tag(3)
            }
            .selectionDisabled()
        }
        .pickerStyle(style))
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            NSApplication.shared.setActivationPolicy(.accessory)
            each(.menu, "menu")
            each(.segmented, "segmented")
            each(.palette, "palette")
            each(.radioGroup, "radioGroup")
            each(.inline, "inline")
        }
    }
}
