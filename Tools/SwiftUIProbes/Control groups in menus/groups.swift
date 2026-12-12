// Probe: what SwiftUI (macOS 15.8) builds for a ControlGroup in each style when
// it sits in a menu, beside plain buttons, read back from the NSMenu items it
// makes. Two hosts: a menu-bar menu (CommandMenu, read from NSApp.mainMenu) and
// a pop-up `Menu` in a window, whose NSMenu is read from the AppKit control
// SwiftUI made for it (no click, no screen capture).
//
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 groups.swift -o "$TMPDIR/groups"
//   "$TMPDIR/groups" | diff groups.out -
import AppKit
import SwiftUI

func describe(_ view: NSView, indent: String) {
    var line = indent + "view \(type(of: view)) frame \(view.frame.integral)"
    if let button = view as? NSButton { line += " button \"\(button.title)\"" }
    if let control = view as? NSSegmentedControl {
        line += " segments \(control.segmentCount):"
        for index in 0..<control.segmentCount {
            line += " \"\(control.label(forSegment: index) ?? "")\""
            if control.image(forSegment: index) != nil { line += "+image" }
        }
    }
    print(line)
    for sub in view.subviews where indent.count < 24 { describe(sub, indent: indent + "  ") }
}

func dump(_ menu: NSMenu, indent: String = "") {
    for item in menu.items {
        if item.isSeparatorItem { print(indent + "----"); continue }
        var line = indent + "\"" + item.title + "\""
        if item.image != nil { line += " (image)" }
        if !item.isEnabled { line += " (disabled)" }
        if item.isHidden { line += " (hidden)" }
        if #available(macOS 14.0, *), item.isSectionHeader { line += " (sectionHeader)" }
        if item.indentationLevel > 0 { line += " (indent \(item.indentationLevel))" }
        if item.submenu != nil { line += " ▸" }
        print(line)
        if let view = item.view { describe(view, indent: indent + "    ") }
        if let sub = item.submenu, indent.count < 12 {
            if #available(macOS 14.0, *), sub.presentationStyle != .regular {
                print(indent + "    (presentationStyle \(sub.presentationStyle.rawValue))")
            }
            dump(sub, indent: indent + "    ")
        }
    }
}

/// The same menu contents for both hosts: each style's group between plain
/// buttons, the groups' buttons with and without images.
struct Contents: View {
    var body: some View {
        Button("Before") {}
        ControlGroup("Default") { Button("D1") {}; Button("D2") {} }
        ControlGroup("Automatic") { Button("A1") {}; Button("A2") {} }.controlGroupStyle(.automatic)
        ControlGroup("Navigation") { Button("N1") {}; Button("N2") {} }.controlGroupStyle(.navigation)
        ControlGroup("Palette") { Button("P1") {}; Button("P2") {} }.controlGroupStyle(.palette)
        ControlGroup("CompactMenu") { Button("C1") {}; Button("C2") {} }.controlGroupStyle(.compactMenu)
        ControlGroup("MenuStyle") { Button("M1") {}; Button("M2") {} }.controlGroupStyle(.menu)
        ControlGroup {
            Button("I1", systemImage: "star") {}
            Button("I2", systemImage: "heart") {}
        } label: {
            Label("Icons", systemImage: "square")
        }
        ControlGroup("PaletteIcons") {
            Button("Q1", systemImage: "star") {}
            Button("Q2", systemImage: "heart") {}
        }
        .controlGroupStyle(.palette)
        ControlGroup("Empty") {}
        ControlGroup { Button("U1") {}; Button("U2") {} }
        ControlGroup { Button("V1") {}; Button("V2") {} }.controlGroupStyle(.palette)
        Picker("PalettePicker", selection: .constant(1)) { Text("K1").tag(1); Text("K2").tag(2) }
            .pickerStyle(.palette)
        Button("After") {}
    }
}

struct Window: View {
    var body: some View {
        Menu("PopUp") { Contents() }
            .frame(width: 200, height: 100)
    }
}

final class Keep: @unchecked Sendable { static var window: NSWindow? }

@main
struct ProbeApp: App {
    var body: some Scene {
        WindowGroup { Text("probe").frame(width: 200, height: 100) }
            .commands {
                CommandMenu("Groups") { Contents() }
            }
    }

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let made = NSWindow(contentViewController: NSHostingController(rootView: Window()))
            made.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            made.orderFront(nil)
            Keep.window = made
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            print("== menu bar")
            if let main = NSApp.mainMenu {
                for item in main.items where item.title == "Groups" {
                    if let sub = item.submenu { dump(sub, indent: "    ") }
                }
            }
            print("== menu bar, drawn")
            guard let groups = NSApp.mainMenu?.items.first(where: { $0.title == "Groups" })?.submenu,
                let host = Keep.window?.contentView
            else { exit(1) }
            whileTracking { groups.cancelTracking() }
            groups.popUp(positioning: nil, at: NSPoint(x: 10, y: 90), in: host)
            print("== pop-up Menu, drawn")
            guard let button = findPopUpButton(host) else {
                print("    (no pop-up button under the window's views)")
                exit(1)
            }
            whileTracking {
                if let menu = button.menu {
                    print("  NSMenu items")
                    dump(menu, indent: "    ")
                    menu.cancelTracking()
                }
            }
            button.performClick(nil)
            exit(0)
        }
    }
}

func findPopUpButton(_ view: NSView) -> NSButton? {
    if let button = view as? NSButton, button.menu != nil || "\(type(of: button))".contains("Popup") { return button }
    for sub in view.subviews { if let found = findPopUpButton(sub) { return found } }
    return nil
}

/// Runs `then` half a second into the next menu's tracking, after printing a
/// row per item the open menu window drew: its height, the item view's class,
/// its text and how many palette cells it holds side by side.
@MainActor func whileTracking(then: @escaping @MainActor () -> Void) {
    let timer = Timer(timeInterval: 0.5, repeats: false) { _ in
        MainActor.assumeIsolated {
            for window in NSApp.windows where window.isVisible && window !== Keep.window
                && "\(type(of: window))".contains("Menu")
            {
                print("  window \(type(of: window)) size \(window.frame.size)")
                if let content = window.contentView { rows(content) }
            }
            then()
        }
    }
    RunLoop.main.add(timer, forMode: .eventTracking)
}

func rows(_ view: NSView) {
    if let row = view as? NSTableRowView {
        let item = row.subviews.first
        var texts: [String] = []
        var cells: [NSView] = []
        func walk(_ view: NSView) {
            if let field = view as? NSTextField, !field.stringValue.isEmpty { texts.append(field.stringValue) }
            if "\(type(of: view))" == "NSPaletteMenuItemView" { cells.append(view) }
            view.subviews.forEach(walk)
        }
        row.subviews.forEach(walk)
        var line = "    row h \(Int(row.frame.height)) \(item.map { "\(type(of: $0))" } ?? "-") \(texts)"
        if !cells.isEmpty {
            line += " palette cells \(cells.count) at x \(cells.map { Int($0.frame.minX) }) y \(cells.map { Int($0.frame.minY) })"
        }
        print(line)
        return
    }
    view.subviews.forEach(rows)
}
