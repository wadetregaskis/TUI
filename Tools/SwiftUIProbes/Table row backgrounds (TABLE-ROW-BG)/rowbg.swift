import AppKit
import SwiftUI

// TABLE-ROW-BG (app feedback from am, 2026-12-13): can a SwiftUI `Table` row on
// macOS have a background of its own, as a `List` row has with
// `.listRowBackground(_:)`? SwiftUI's interface gives `TableRowContent` no
// background modifier (macOS 26.2 SDK: selectionDisabled, draggable,
// dropDestination, itemProvider, onInsert, onHover, contextMenu only), and
// `.listRowBackground` is a `View` modifier, so `TableRow(x).listRowBackground(…)`
// does not compile (rowbg-tablerow.swift). What is left is the modifier on a
// cell's view, which this probe measures:
//
// 1. `.listRowBackground(Color.red)` on row 1's first-column cell, row 1 not
//    selected: is any of row 1 red (the cell, the second column, the gap)?
// 2. The same with row 1 selected.
// 3. A `List` row with `.listRowBackground(Color.red)`, unselected and selected:
//    the baseline (how far across the row the fill runs; whether the selection
//    is drawn over it).
// 4. `.background(Color.red)` on the cell, for comparison.
// 5. Each selected case again with the accent ("emphasised") selection a key
//    window draws.
//
// Each row is sampled 3 pt below its top edge (above the text) at its left
// edge, the middle of each column, and the last points of column 0 (the
// spacing between the columns), printing the pixel's sRGB (r,g,b); a "profile"
// samples row 1 every 20 pt down its middle.
//
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 rowbg.swift -o "$TMPDIR/rowbg" && "$TMPDIR/rowbg"

struct Item: Identifiable, Hashable { let id: Int; var name: String { "Row \(id)" } }
let items = (0..<4).map(Item.init)

@MainActor var keep: [NSWindow] = []
final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }

@MainActor func tables(_ v: NSView) -> [NSTableView] {
    var out: [NSTableView] = []
    if let t = v as? NSTableView { out.append(t) }
    for c in v.subviews { out += tables(c) }
    return out
}

@MainActor func sample<V: View>(_ name: String, _ view: V, profile: Bool = false, emphasise: Bool = false) {
    let size = CGSize(width: 400, height: 220)
    let h = NSHostingView(rootView: view)
    h.frame = NSRect(origin: .zero, size: size)
    let w = KeyWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.titled],
        backing: .buffered, defer: false)
    w.contentView = h
    w.makeKeyAndOrderFront(nil)
    keep.append(w)
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))
    h.layoutSubtreeIfNeeded()
    if emphasise {
        // The window cannot become key here (a process started from a shell is not
        // made active), so its selection is the grey, unemphasised one. Marking the
        // row views emphasised draws the accent selection a key window would.
        for t in tables(h) {
            for r in 0..<t.numberOfRows { t.rowView(atRow: r, makeIfNecessary: false)?.isEmphasized = true }
        }
        h.display()
    }
    guard let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { print("no rep"); return }
    h.cacheDisplay(in: h.bounds, to: rep)
    func pixel(_ p: CGPoint) -> String {
        let x = Int(p.x) * rep.pixelsWide / Int(h.bounds.width)
        let yView = h.isFlipped ? p.y : h.bounds.height - p.y
        let y = Int(yView) * rep.pixelsHigh / Int(h.bounds.height)
        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return "?" }
        return String(format: "(%.2f,%.2f,%.2f)", c.redComponent, c.greenComponent, c.blueComponent)
    }
    for t in tables(h) {
        print("\(name): columns=\(t.numberOfColumns) intercell=\(t.intercellSpacing) rows=\(t.numberOfRows) selected=\(Array(t.selectedRowIndexes)) key=\(w.isKeyWindow)")
        for r in 0..<min(t.numberOfRows, 3) {
            let row = t.rect(ofRow: r)
            var line = "  row\(r):"
            if t.numberOfColumns >= 2 {
                let c0 = t.rect(ofColumn: 0), c1 = t.rect(ofColumn: 1)
                // Near the row's top edge, above the text's glyphs; `rect(ofColumn:)`
                // includes the intercell spacing, so "gap" is the last points of
                // column 0, between its cell and column 1.
                let y = row.minY + 3
                let points = [
                    ("left", CGPoint(x: row.minX + 2, y: y)),
                    ("col0", CGPoint(x: c0.midX, y: y)),
                    ("gap", CGPoint(x: c0.maxX - 3, y: y)),
                    ("col1", CGPoint(x: c1.midX, y: y)),
                ]
                for (label, p) in points { line += " \(label)=\(pixel(t.convert(p, to: h)))" }
            } else {
                for (label, x) in [("left", row.minX + 2), ("mid", row.midX), ("right", row.maxX - 8)] {
                    line += " \(label)=\(pixel(t.convert(CGPoint(x: x, y: row.minY + 3), to: h)))"
                }
            }
            print(line)
        }
        if profile {
            let row = t.rect(ofRow: 1)
            var line = "  row1 profile (every 20 pt):"
            for x in stride(from: row.minX + 1, to: row.maxX, by: 20) {
                line += " \(Int(x))=\(pixel(t.convert(CGPoint(x: x, y: row.midY), to: h)))"
            }
            print(line)
            if !emphasise { print("  col0=\(t.rect(ofColumn: 0)) col1=\(t.rect(ofColumn: 1)) row1=\(row)") }
        }
    }
}

struct TableCase: View {
    let selected: Int?
    let useBackground: Bool
    @State private var selection: Int?
    init(selected: Int?, useBackground: Bool = false) {
        self.selected = selected
        self.useBackground = useBackground
        _selection = State(initialValue: selected)
    }
    var body: some View {
        Table(items, selection: $selection) {
            TableColumn("Name") { item in
                if useBackground {
                    Text(item.name).frame(maxWidth: .infinity, alignment: .leading)
                        .background(item.id == 1 ? Color.red : Color.clear)
                } else {
                    Text(item.name).listRowBackground(item.id == 1 ? Color.red : nil)
                }
            }
            TableColumn("ID") { item in Text(String(item.id)) }
        }
    }
}

struct ListCase: View {
    @State private var selection: Int?
    init(selected: Int?) { _selection = State(initialValue: selected) }
    var body: some View {
        List(items, selection: $selection) { item in
            Text(item.name).listRowBackground(item.id == 1 ? Color.red : nil)
        }
    }
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.regular)
            NSApp.finishLaunching()
            NSApp.activate(ignoringOtherApps: true)
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
            print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
            sample("table listRowBackground on cell, row 1 unselected", TableCase(selected: 0))
            sample("table listRowBackground on cell, row 1 selected", TableCase(selected: 1))
            sample("table .background on cell, row 1 unselected", TableCase(selected: 0, useBackground: true), profile: true)
            sample("table .background on cell, row 1 selected", TableCase(selected: 1, useBackground: true))
            sample("table listRowBackground, bordered, row 1 unselected",
                   TableCase(selected: 0).tableStyle(.bordered(alternatesRowBackgrounds: true)))
            sample("list listRowBackground, row 1 unselected", ListCase(selected: 0))
            sample("list listRowBackground, row 1 selected", ListCase(selected: 1))
            sample("table listRowBackground on cell, row 1 selected, emphasised", TableCase(selected: 1), emphasise: true)
            sample("table .background on cell, row 1 selected, emphasised",
                   TableCase(selected: 1, useBackground: true), profile: true, emphasise: true)
            sample("list listRowBackground, row 1 selected, emphasised", ListCase(selected: 1), emphasise: true)
        }
    }
}
