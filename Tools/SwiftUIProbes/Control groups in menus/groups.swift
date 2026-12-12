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
        if item.state == .on { line += " (on)" }
        if item.state == .mixed { line += " (mixed)" }
        if item.isHidden { line += " (hidden)" }
        if #available(macOS 14.0, *), item.isSectionHeader { line += " (sectionHeader)" }
        if item.indentationLevel > 0 { line += " (indent \(item.indentationLevel))" }
        if item.submenu != nil { line += " ▸" }
        print(line)
        if let view = item.view { describe(view, indent: indent + "    ") }
        if let sub = item.submenu, indent.count < 12 {
            if #available(macOS 14.0, *), sub.presentationStyle != .regular {
                print(indent + "    (presentationStyle \(sub.presentationStyle.rawValue), selectionMode \(sub.selectionMode.rawValue), selected \(sub.selectedItems.map(\.title)))")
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
        // Which of a palette picker's cells shows the selection, and how: the
        // second selected here, and one with icons.
        Picker("PaletteSecond", selection: .constant(2)) { Text("J1").tag(1); Text("J2").tag(2); Text("J3").tag(3) }
            .pickerStyle(.palette)
        Picker("PaletteIconPicker", selection: .constant(1)) {
            Label("H1", systemImage: "star").tag(1)
            Label("H2", systemImage: "heart").tag(2)
        }
        .pickerStyle(.palette)
        Picker("PaletteCustom", selection: .constant(1)) {
            Label("F1", systemImage: "star").tag(1)
            Label("F2", systemImage: "heart").tag(2)
        }
        .pickerStyle(.palette)
        .paletteSelectionEffect(.custom)
        Picker("PaletteFill", selection: .constant(1)) {
            Label("G1", systemImage: "star").tag(1)
            Label("G2", systemImage: "heart").tag(2)
        }
        .pickerStyle(.palette)
        .paletteSelectionEffect(.symbolVariant(.fill))
        Picker("PaletteCustomText", selection: .constant(1)) { Text("E1").tag(1); Text("E2").tag(2) }
            .pickerStyle(.palette)
            .paletteSelectionEffect(.custom)
        // An unlabelled group's title: of each style, of image-only buttons,
        // of buttons with icons and titles, of a mix, and of three.
        ControlGroup { Button {} label: { Image(systemName: "star") }; Button {} label: { Image(systemName: "heart") } }
        ControlGroup { Button("W1", systemImage: "star") {}; Button("W2", systemImage: "heart") {} }
        ControlGroup {
            Button("X1", systemImage: "star") {}.labelStyle(.iconOnly)
            Button("X2", systemImage: "heart") {}.labelStyle(.iconOnly)
        }
        ControlGroup { Button("Y1") {}; Button {} label: { Image(systemName: "heart") } }
        ControlGroup { Button("Z1") {}; Button("Z2") {}; Button("Z3") {} }
        ControlGroup { Button("UA1") {}; Button("UA2") {} }.controlGroupStyle(.automatic)
        ControlGroup { Button("UN1") {}; Button("UN2") {} }.controlGroupStyle(.navigation)
        ControlGroup { Button("UC1") {}; Button("UC2") {} }.controlGroupStyle(.compactMenu)
        ControlGroup { Button("UM1") {}; Button("UM2") {} }.controlGroupStyle(.menu)
        ControlGroup { Button("T1") {}; Toggle("T2", isOn: .constant(true)) }
        ControlGroup { Button { } label: { Text("S1"); Text("S2") }; Button("S3") {} }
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

@MainActor func rows(_ view: NSView) {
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
        for cell in cells { describeCell(cell) }
        return
    }
    view.subviews.forEach(rows)
}

/// A palette cell's views, its accessibility and its pixels: what tells a
/// selected cell from the others.
@MainActor func describeCell(_ cell: NSView) {
    var line = "      cell w \(Int(cell.frame.width)) h \(Int(cell.frame.height))"
    line += " ax \(cell.accessibilityRole()?.rawValue ?? "-")"
    line += " title \"\(cell.accessibilityTitle() ?? cell.accessibilityLabel() ?? "")\""
    if let value = cell.accessibilityValue() { line += " value \(value)" }
    if cell.isAccessibilitySelected() { line += " selected" }
    var views: [String] = []
    func walk(_ view: NSView, depth: Int) {
        guard depth < 6 else { return }
        var name = "\(type(of: view))"
        if let image = view as? NSImageView, let picture = image.image {
            name += "(\(picture.accessibilityDescription ?? picture.name() ?? "image"))"
        }
        if view.isHidden { name += "[hidden]" }
        if view.alphaValue < 1 { name += "[alpha \(view.alphaValue)]" }
        if let layer = view.layer, let colour = layer.backgroundColor, colour.alpha > 0 { name += "[bg]" }
        if let layer = view.layer, layer.borderWidth > 0 { name += "[border \(layer.borderWidth)]" }
        views.append(String(repeating: ".", count: depth) + name)
        view.subviews.forEach { walk($0, depth: depth + 1) }
    }
    walk(cell, depth: 0)
    line += " views " + views.joined(separator: " ")
    // Ink: the share of the cell's pixels that are not clear, and the mean
    // colour of those — a selected cell drawn on a fill shows as more ink.
    if let rep = cell.bitmapImageRepForCachingDisplay(in: cell.bounds) {
        cell.cacheDisplay(in: cell.bounds, to: rep)
        var inked = 0
        var red = 0.0, green = 0.0, blue = 0.0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let colour = rep.colorAt(x: x, y: y), colour.alphaComponent > 0.05 else { continue }
                inked += 1
                let rgb = colour.usingColorSpace(.sRGB) ?? colour
                red += rgb.redComponent; green += rgb.greenComponent; blue += rgb.blueComponent
            }
        }
        let total = max(1, rep.pixelsWide * rep.pixelsHigh)
        let mean = inked == 0 ? "-" : String(format: "%.2f %.2f %.2f", red / Double(inked), green / Double(inked), blue / Double(inked))
        line += String(format: " ink %.2f", Double(inked) / Double(total)) + " mean " + mean
    }
    print(line)
}
